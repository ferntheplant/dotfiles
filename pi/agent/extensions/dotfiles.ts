import { execFile, spawn } from "node:child_process";
import { accessSync, constants, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { truncateToWidth } from "@earendil-works/pi-tui";

const HOME = homedir();
const STATUSLINE_SCRIPT = join(HOME, "dotfiles", "scripts", "agent_statusline.py");
const TAILNET_SCRIPT = join(HOME, "dotfiles", "scripts", "tailnet-name.sh");
const OTEL_COLLECTOR = join(HOME, ".local", "bin", "otel-ondemand");
const TRACE_PUSH = join(HOME, ".local", "bin", "trace-push");

function isExecutable(path: string): boolean {
	try {
		accessSync(path, constants.X_OK);
		return true;
	} catch {
		return false;
	}
}

function runCommand(command: string, args: string[], timeoutMs = 5000): Promise<string> {
	return new Promise((resolve) => {
		execFile(command, args, { timeout: timeoutMs, encoding: "utf8" }, (error, stdout) => {
			resolve(error ? "" : stdout.trim());
		});
	});
}

function fireAndForget(command: string, args: string[], timeoutMs = 10000): void {
	if (!isExecutable(command)) return;
	execFile(command, args, { timeout: timeoutMs }, () => {});
}

function normalizeModelSlug(model: string): string {
	return model
		.toLowerCase()
		.replace(/^.*\//, "")
		.replace(/\[.*\]$/, "")
		.replace(/[^a-z0-9._-]+/g, "-")
		.replace(/^-+|-+$/g, "");
}

async function readTailnetHost(): Promise<string> {
	const stateDir = process.env.XDG_STATE_HOME || join(HOME, ".local", "state");
	try {
		const cached = readFileSync(join(stateDir, "dotfiles", "tailnet-name"), "utf8").trim();
		if (cached) return cached;
	} catch {}
	if (isExecutable(TAILNET_SCRIPT)) {
		return runCommand(TAILNET_SCRIPT, [], 5000);
	}
	return "";
}

async function readRexContext(): Promise<string> {
	if (!process.env.REX_SESSION && !process.env.REX_BLOCK) return "";
	return runCommand("rex", ["__internal", "session-start", "--agent", "pi", "--feature-session-naming=false"], 5000);
}

function renderStatusline(payload: string): Promise<string[] | null> {
	return new Promise((resolve) => {
		const child = spawn("python3", [STATUSLINE_SCRIPT, "pi"], {
			stdio: ["pipe", "pipe", "ignore"],
		});
		let stdout = "";
		let settled = false;
		const timer = setTimeout(() => {
			if (!settled) {
				settled = true;
				child.kill("SIGKILL");
				resolve(null);
			}
		}, 1500);
		child.stdout.setEncoding("utf8");
		child.stdout.on("data", (chunk: string) => {
			stdout += chunk;
		});
		child.on("error", () => {
			if (!settled) {
				settled = true;
				clearTimeout(timer);
				resolve(null);
			}
		});
		child.on("close", (code) => {
			if (!settled) {
				settled = true;
				clearTimeout(timer);
				if (code === 0 && stdout.trim().length > 0) {
					resolve(stdout.replace(/\r?\n$/, "").split("\n"));
				} else {
					resolve(null);
				}
			}
		});
		child.stdin.on("error", () => {});
		child.stdin.end(payload);
	});
}

function sanitizeStatus(text: string): string {
	return text.replace(/[\r\n\t]/g, " ").replace(/ +/g, " ").trim();
}

export default function dotfilesExtension(pi: ExtensionAPI) {
	let rexContext = "";
	let tailnetHost = "";
	let triggerFooterRefresh: (() => void) | null = null;

	// Completed-turn metrics for the second footer row.
	let turnStart: number | null = null;
	let firstStreamAt: number | null = null;
	let firstTextAt: number | null = null;
	let textEndAt: number | null = null;
	let thinkingStartAt: number | null = null;
	let thinkingMs = 0;
	let sawText = false;
	let sawToolCall = false;
	let runSamples: Array<[number, number]> = [];
	let runWaitSeconds = 0;
	let completedTurn: { ended: number; samples: Array<[number, number]>; wait_seconds?: number } | null = null;

	function resetTurnMetrics(): void {
		turnStart = null;
		firstStreamAt = null;
		firstTextAt = null;
		textEndAt = null;
		thinkingStartAt = null;
		thinkingMs = 0;
		sawText = false;
		sawToolCall = false;
	}

	pi.on("session_start", async (_event, ctx) => {
		const [rex, host] = await Promise.all([readRexContext(), readTailnetHost()]);
		rexContext = rex;
		tailnetHost = host;

		fireAndForget(OTEL_COLLECTOR, []);
		if (isExecutable(OTEL_COLLECTOR)) {
			fireAndForget(TRACE_PUSH, ["all", "--background"]);
		}

		if (!ctx.hasUI) return;

		ctx.ui.setFooter((tui, theme, footerData) => {
			let disposed = false;
			let cachedLines: string[] = [];
			let lastKey = "";
			let lastWidth = 80;
			let inFlight = false;
			let pending = false;

			const buildPayload = (width: number) => {
				const usage = ctx.getContextUsage();
				const model = ctx.model;
				return JSON.stringify({
					cwd: ctx.cwd,
					branch: footerData.getGitBranch() ?? "",
					context_window: {
						used_percentage: usage?.percent ?? null,
					},
					model: {
						id: model?.id ?? "",
						display_name: model?.name || model?.id || "Pi",
						effort: model?.reasoning ? pi.getThinkingLevel() : "",
					},
					terminal_width: width,
					turn: completedTurn,
				});
			};

			const refresh = (width: number) => {
				if (disposed) return;
				lastWidth = width;
				const payload = buildPayload(width);
				if (payload === lastKey && cachedLines.length > 0) return;
				if (inFlight) {
					pending = true;
					return;
				}
				inFlight = true;
				pending = false;
				lastKey = payload;
				void renderStatusline(payload).then((lines) => {
					inFlight = false;
					if (disposed) return;
					if (lines) {
						cachedLines = lines;
						tui.requestRender();
					}
					if (pending) {
						pending = false;
						refresh(lastWidth);
					}
				});
			};

			triggerFooterRefresh = () => refresh(lastWidth);
			const unsubBranch = footerData.onBranchChange(() => refresh(lastWidth));
			refresh(lastWidth);

			return {
				dispose() {
					disposed = true;
					unsubBranch();
					triggerFooterRefresh = null;
				},
				invalidate() {
					lastKey = "";
				},
				render(width: number): string[] {
					refresh(width);
					const lines = cachedLines.map((line) => truncateToWidth(line, width));
					const statuses = footerData.getExtensionStatuses();
					if (statuses.size > 0) {
						const text = Array.from(statuses.entries())
							.sort(([a], [b]) => a.localeCompare(b))
							.map(([, value]) => sanitizeStatus(value))
							.join(" ");
						lines.push(truncateToWidth(theme.fg("dim", text), width));
					}
					return lines.length > 0 ? lines : [""];
				},
			};
		});
	});

	pi.on("before_agent_start", (event, ctx) => {
		if (rexContext) {
			event.systemPromptOptions.sections.rex_terminal = rexContext;
		}
		if (tailnetHost) {
			const slug = normalizeModelSlug(ctx.model?.id || "pi") || "pi";
			const identity = `${slug}+pi@${tailnetHost}`;
			event.systemPromptOptions.sections.agent_identity =
				`Your agent identity is ${identity}. End each git commit message with this trailer, ` +
				`in place of any other Co-Authored-By trailer for yourself:\n` +
				`Co-Authored-By: ${identity} <${identity}>`;
		}
	});

	pi.on("agent_start", () => {
		completedTurn = null;
		runSamples = [];
		runWaitSeconds = 0;
		resetTurnMetrics();
		triggerFooterRefresh?.();
	});

	pi.on("turn_start", () => {
		resetTurnMetrics();
		turnStart = Date.now() / 1000;
	});

	pi.on("message_update", (event) => {
		const now = Date.now() / 1000;
		const kind = event.assistantMessageEvent.type;
		if (kind === "thinking_start" || kind === "thinking_delta") {
			if (firstStreamAt === null) firstStreamAt = now;
			if (thinkingStartAt === null) thinkingStartAt = now;
		} else if (kind === "thinking_end") {
			if (thinkingStartAt !== null) {
				thinkingMs += (now - thinkingStartAt) * 1000;
				thinkingStartAt = null;
			}
		} else if (kind === "text_start" || kind === "text_delta") {
			if (firstStreamAt === null) firstStreamAt = now;
			if (firstTextAt === null) firstTextAt = now;
			sawText = true;
			textEndAt = now;
		} else if (kind === "text_end") {
			textEndAt = now;
		} else if (kind === "toolcall_start" || kind === "toolcall_delta" || kind === "toolcall_end") {
			sawToolCall = true;
		}
	});

	pi.on("message_end", (event) => {
		if (event.message.role !== "assistant") return;
		const msg = event.message;
		const hasToolCall = sawToolCall || msg.content.some((block) => block.type === "toolCall");
		if (sawText && !hasToolCall && firstTextAt !== null && textEndAt !== null) {
			const output = msg.usage?.output ?? 0;
			const reasoning = msg.usage?.reasoning;
			const hasReasoningSplit = typeof reasoning === "number" && reasoning > 0;
			let tokens = 0;
			let streamSec = 0;
			if (hasReasoningSplit) {
				tokens = output - reasoning;
				streamSec = textEndAt - firstTextAt;
			} else if (thinkingMs === 0) {
				tokens = output;
				streamSec = textEndAt - firstTextAt;
			} else {
				tokens = output;
				streamSec = textEndAt - (firstStreamAt ?? firstTextAt);
			}
			if (tokens >= 2 && streamSec >= 0.05) {
				runSamples.push([tokens, streamSec]);
				if (turnStart !== null && firstStreamAt !== null && firstStreamAt >= turnStart) {
					runWaitSeconds += firstStreamAt - turnStart;
				}
			}
		}
		triggerFooterRefresh?.();
	});

	pi.on("turn_end", () => {
		triggerFooterRefresh?.();
	});

	pi.on("agent_settled", (event) => {
		if (!event.aborted) {
			completedTurn = {
				ended: Date.now() / 1000,
				samples: runSamples,
				...(runSamples.length > 0 ? { wait_seconds: runWaitSeconds } : {}),
			};
		} else {
			completedTurn = null;
		}
		triggerFooterRefresh?.();
		fireAndForget(TRACE_PUSH, ["pi"]);
	});

	pi.on("model_select", () => {
		triggerFooterRefresh?.();
	});

	pi.on("thinking_level_select", () => {
		triggerFooterRefresh?.();
	});

	pi.on("session_shutdown", () => {
		fireAndForget(TRACE_PUSH, ["pi"]);
	});
}
