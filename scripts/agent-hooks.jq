# Replace user-scoped hooks with Rex and the installed telemetry helpers.
def agent_hooks($agent; $rex; $identity; $collector; $push):
  def hook($command; $timeout): {type: "command", command: $command, timeout: $timeout};
  def group($handlers): {hooks: $handlers};
  def push_hook($timeout): group([hook($push + " " + $agent; $timeout)]);
  {
    SessionStart: ([group([$rex])] + (
      [if $collector != "" then hook($collector; 10) else empty end,
       if $push != "" and $collector != "" then hook($push + " all --background"; 10) else empty end]
      | if length > 0 then [group(.)] else [] end
    ) + [group([$identity])])
  }
  + (if $push != "" then {
      Stop: [push_hook(10)],
      SessionEnd: [push_hook(if $agent == "codex" then 3 else 10 end)]
    } else {} end);
