-- Use Cmd for Rex shortcuts so Ctrl and Alt reach the terminal.
rex.bind("cmd+ctrl+h", "pane.focus.left")
rex.bind("cmd+ctrl+j", "pane.focus.down")
rex.bind("cmd+ctrl+k", "pane.focus.up")
rex.bind("cmd+ctrl+l", "pane.focus.right")

-- Keep Cmd+Shift+[ and Cmd+Shift+] for Rex tabs.
rex.unbind("ctrl+tab", "client.tab.next")
rex.unbind("ctrl+shift+tab", "client.tab.previous")
rex.unbind("ctrl+shift+up", "client.tab.move.backward")
rex.unbind("ctrl+shift+down", "client.tab.move.forward")
rex.bind("cmd+ctrl+up", "client.tab.move.backward")
rex.bind("cmd+ctrl+down", "client.tab.move.forward")

-- Send Alt+arrow as itself. The shell binds it to word movement.
rex.unbind("alt+left", "pane.send_key")
rex.unbind("alt+right", "pane.send_key")

-- Floating panes, for a quick command that should not resize the splits.
-- A minimized float stays in its tab, and its program keeps running.
rex.bind("cmd+alt+shift+f", "pane.new_floating")

-- The window of a block, the layer that holds it, and the block itself.
local function find_block(view, block_id)
  for _, w in ipairs(view.windows or {}) do
    for _, layer in ipairs(w.layers or {}) do
      for _, b in ipairs(layer.blocks or {}) do
        if b.block_id == block_id then return w, layer, b end
      end
    end
  end
end

rex.action{
  name = "float_toggle",
  title = "Minimize or Restore Floating Pane",
  description = "Minimize the focused float. Outside a float, bring back the newest minimized float in this tab.",
  keywords = "float floating minimize restore toggle scratch",
  run = function(ctx)
    local view, err = rex.session.view{}
    if not view then error(err, 0) end
    local window, layer = find_block(view, ctx.block_id)
    if not window then return end
    if layer.kind == "floating" and layer.state ~= "minimized" then
      local _, e = rex.session.set_layer_state{ layer_id = layer.layer_id, state = "minimized" }
      if e then error(e, 0) end
      return
    end
    -- Later layers sit in front, so the last minimized one is the newest.
    local newest
    for _, l in ipairs(window.layers or {}) do
      if l.kind == "floating" and l.state == "minimized" then newest = l end
    end
    if not newest then return end
    local _, e = rex.session.set_layer_state{ layer_id = newest.layer_id, state = "normal", focus = true }
    if e then error(e, 0) end
  end,
}
rex.bind("cmd+shift+m", "float_toggle")

local TERMINAL = "com.superlogical.terminal"

-- The working directory of a pane's foreground program, or nil.
local function pane_cwd(block_id)
  local p = rex.block.call(TERMINAL, "process", { block_id = block_id })
  local cwd = p and ((p.foreground or {}).cwd or (p.child or {}).cwd)
  if cwd then return cwd end
  local pwd = rex.block.call(TERMINAL, "pwd", { block_id = block_id })
  return pwd and pwd.path or nil
end

-- Cmd+Enter splits the pane like Rex's default Split Pane Best Fit, and the new pane starts in this
-- pane's working directory.
rex.bind("cmd+enter", function(ctx)
  if not ctx.block_id then return false end
  local view = rex.session.view{}
  if not view then return false end
  local _, _, block = find_block(view, ctx.block_id)
  if not block then return false end
  local size = rex.block.call(TERMINAL, "size", { block_id = ctx.block_id }) or {}
  local wide = (size.columns or 0) * (size.cell_width_px or 1) >= (size.rows or 0) * (size.cell_height_px or 1)
  rex.session.new_split{
    anchor_id = ctx.block_id,
    direction = wide and "horizontal" or "vertical",
    side = "after",
    focus = true,
    layout = rex.layout.block{ flavor = TERMINAL .. ".shell", options = { cwd = pane_cwd(ctx.block_id) } },
  }
  return true
end)

-- >>> leaf >>>
-- Managed by `leaf rex install`; `leaf rex uninstall` removes it.
-- plugin: 8e02d386c4841931
dofile("/Users/fjorn/.config/rex/plugins/leaf/init.lua").setup({ bin = { "/Users/fjorn/.local/share/mise/installs/github-deepanshu-mishraa-leaf/latest/leaf" } })
-- open: idle
-- <<< leaf <<<
