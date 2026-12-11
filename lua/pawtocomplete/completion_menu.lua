local api = vim.api
local lsp = vim.lsp
local fn = vim.fn
local paw = require('pawtocomplete.paw')

local M = {}

local default_config = {
  keymap = {
    up = '<C-p>',
    down = '<C-n>',
    select = '<CR>',
    close = '<C-e>'
  },
  window = {
    symbol_width = 3,
    label_width = 38,
    detail_width = 20,
    max_height = 10,
    relative = 'cursor',
    style = 'minimal',
    border = 'rounded',
    zindex = 1001,
    row = 1,
    col = 0
  },
  item_defaults = {
    kind = 1,
    label = '',
    detail = '',
  }
}

local context = {
  config = default_config,
  ns_id = api.nvim_create_namespace('pawtocomplete.menu'),
  buf = nil,
  win = nil,
  preview_buf = nil,
  preview_win = nil,
  items = {},
  selected_idx = 1,
  on_select = nil,
  on_preview = nil,
}


local function compute_popup_layout(num_items, content_width)
  local config = context.config
  local has_border = config.window.border and config.window.border ~= 'none' and config.window.border ~= ''
  local border_pad = has_border and 2 or 0

  local status_pad = vim.o.laststatus > 0 and 1 or 0
  local screen_lines = math.max(1, vim.o.lines - vim.o.cmdheight - status_pad)
  local screen_cols = math.max(1, vim.o.columns)
  local pos = api.nvim_win_get_cursor(0)
  local spos = fn.screenpos(0, pos[1], pos[2] + 1)
  local screen_row = (spos and spos.row and spos.row > 0) and spos.row or fn.screenrow()
  local screen_col = (spos and spos.col and spos.col > 0) and spos.col or fn.screencol()

  local space_below = math.max(1, screen_lines - screen_row - border_pad)
  local space_above = math.max(1, screen_row - 1 - border_pad)
  local desired_height = math.min(num_items, config.window.max_height)

  local anchor = 'NW'
  local row = config.window.row
  local avail_h = space_below
  if desired_height > space_below and space_above > space_below then
    anchor = 'SW'
    row = 0
    avail_h = space_above
  end

  local content_height = math.max(1, math.min(desired_height, avail_h))
  local max_content_w = math.max(1, screen_cols - border_pad)
  local clamped_width = math.max(1, math.min(content_width, max_content_w))
  local total_width = clamped_width + border_pad

  local col = config.window.col
  local cursor_x = screen_col - 1
  local cursor_y = screen_row - 1
  if cursor_x + col + total_width > screen_cols then
    col = math.max(-cursor_x, screen_cols - total_width - cursor_x)
  end

  local menu_left = cursor_x + col
  local menu_top = anchor == 'SW'
    and (cursor_y + row - (content_height + border_pad))
    or (cursor_y + row)

  return {
    anchor = anchor,
    row = row,
    col = col,
    width = clamped_width,
    height = content_height,
    menu_top = menu_top,
    menu_left = menu_left,
    has_border = has_border,
    border_pad = border_pad,
    screen_lines = screen_lines,
    screen_cols = screen_cols,
  }
end

local function create_popup()
  local buf = api.nvim_create_buf(false, true)
  api.nvim_set_option_value('bufhidden', 'wipe', { buf = buf })
  api.nvim_set_option_value('buftype', 'nofile', { buf = buf })
  api.nvim_set_option_value('filetype', 'PopupMenu', { buf = buf })

  local config = context.config
  local initial_width = config.window.symbol_width + config.window.label_width + config.window.detail_width + 4
  local layout = compute_popup_layout(#context.items, initial_width)
  context.layout = layout

  local win = api.nvim_open_win(buf, false, {
    relative = config.window.relative,
    anchor = layout.anchor,
    row = layout.row,
    col = layout.col,
    width = layout.width,
    height = layout.height,
    style = config.window.style,
    border = config.window.border,
    zindex = config.window.zindex
  })

  -- Set window options similar to completion popup
  api.nvim_set_option_value('winhl', 'Normal:Pmenu,CursorLine:PmenuSel,FloatBorder:PmenuBorder', { win = win })
  api.nvim_set_option_value('cursorline', true, { win = win })
  api.nvim_set_option_value('scrolloff', 0, { win = win })
  api.nvim_set_option_value('sidescrolloff', 0, { win = win })

  -- Ensure no line numbers etc.
  api.nvim_set_option_value('number', false, { win = win })
  api.nvim_set_option_value('relativenumber', false, { win = win })
  api.nvim_set_option_value('signcolumn', 'no', { win = win })
  api.nvim_set_option_value('foldenable', false, { win = win })
  return buf, win
end

local function create_preview_window(_)
  if not context.win or not api.nvim_win_is_valid(context.win) then
    return
  end

  local total = #context.items
  local current_selected = context.selected_idx
  local item = context.items[current_selected]
  if not item then
    return
  end

  local buf = context.preview_buf
  if not buf or not api.nvim_buf_is_valid(buf) then
    buf = api.nvim_create_buf(false, true)
    api.nvim_set_option_value('bufhidden', 'wipe', { buf = buf })
    api.nvim_set_option_value('buftype', 'nofile', { buf = buf })
    context.preview_buf = buf
  end

  local emoji = paw.cat_emoji() or '🐱'
  local cost = item.cost or 0
  local stars = paw.get_stars(cost)

  local cost_display = string.format("%.2f", cost)
  local info = string.format(" %s  %d/%d  %s  Cost: %s", emoji, current_selected, total, stars, cost_display)
  local lines = { info }

  local popup_width = api.nvim_win_get_width(context.win)
  local popup_height = api.nvim_win_get_height(context.win)
  local layout = context.layout or compute_popup_layout(total, popup_width)
  local border_pad = layout.border_pad

  local menu_top = layout.menu_top
  local menu_left = layout.menu_left
  local space_right = layout.screen_cols - (menu_left + popup_width + border_pad)
  local space_left = menu_left
  local min_side_total = 25 + border_pad

  local placement = 'below'
  local doc_width = popup_width
  local max_v_space = math.max(1, layout.screen_lines - menu_top - border_pad)

  if space_right >= min_side_total and (space_right >= popup_width + border_pad or space_right >= space_left) then
    placement = 'right'
    doc_width = math.max(1, math.min(popup_width, space_right - border_pad))
  elseif space_left >= min_side_total then
    placement = 'left'
    doc_width = math.max(1, math.min(popup_width, space_left - border_pad))
  elseif layout.anchor == 'SW' then
    placement = 'above'
    max_v_space = math.max(1, menu_top - border_pad)
  else
    placement = 'below'
    max_v_space = math.max(1, layout.screen_lines - (menu_top + popup_height + border_pad) - border_pad)
  end

  local min_preview_width = (context.config.window and context.config.window.preview_min_width) or 20
  if doc_width < min_preview_width then
    if context.preview_win and api.nvim_win_is_valid(context.preview_win) then
      api.nvim_win_close(context.preview_win, true)
      context.preview_win = nil
    end
    return
  end

  local doc = item.documentation
  if doc then
    table.insert(lines, string.rep('─', doc_width))
    if type(doc) == 'table' then
      doc = doc.value or ''
    end
    for _, l in ipairs(vim.split(doc, '\n')) do
      table.insert(lines, l)
    end
  end

  api.nvim_buf_set_lines(buf, 0, -1, false, lines)

  local doc_height = math.max(1, math.min(#lines, 15, max_v_space))
  local preview_row = menu_top
  local preview_col = menu_left
  if placement == 'right' then
    preview_col = menu_left + popup_width + border_pad
  elseif placement == 'left' then
    preview_col = math.max(0, menu_left - (doc_width + border_pad))
  elseif placement == 'above' then
    preview_row = math.max(0, menu_top - (doc_height + border_pad))
  else
    preview_row = menu_top + popup_height + border_pad
  end

  local win_opts = {
    relative = 'editor',
    anchor = 'NW',
    row = preview_row,
    col = preview_col,
    width = doc_width,
    height = doc_height,
  }

  if context.preview_win and api.nvim_win_is_valid(context.preview_win) then
    api.nvim_win_set_config(context.preview_win, win_opts)
  else
    win_opts.style = 'minimal'
    win_opts.border = context.config.window.border or 'rounded'
    win_opts.zindex = context.config.window.zindex + 1
    local win = api.nvim_open_win(buf, false, win_opts)
    api.nvim_set_option_value('winhl', 'Normal:Pmenu,FloatBorder:PmenuBorder', { win = win })
    context.preview_win = win
  end

  if doc then
    api.nvim_set_option_value('filetype', 'markdown', { buf = buf })
  else
    api.nvim_set_option_value('filetype', '', { buf = buf })
  end
end

local hl_groups = {
  'Normal',     -- Text
  'Function',   -- Method
  'Function',   -- Function
  'Type',       -- Constructor
  'Identifier', -- Field
  'Identifier', -- Variable
  'Type',       -- Class
  'Type',       -- Interface
  'Keyword',    -- Module
  'Keyword',    -- Property
  'Constant',   -- Unit
  'Constant',   -- Value
  'Constant',   -- Enum
  'Keyword',    -- Keyword
  'Function',   -- Snippet
  'Constant',   -- Color
  'Type',       -- File
  'Function',   -- Reference
  'Directory',  -- Folder
  'Constant',   -- EnumMember
  'Constant',   -- Constant
  'Keyword',    -- Struct
  'Normal',     -- Event
  'Operator',   -- Operator
  'Type',       -- TypeParameter
}


local SYMBOLS = {
  Text = "󰉿",
  Method = "󰆧",
  Function = "󰊕",
  Constructor = "",
  Field = "󰜢",
  Variable = "󰀫",
  Class = "󰠱",
  Interface = "",
  Module = "",
  Property = "󰜢",
  Unit = "󰑭",
  Value = "󰎠",
  Enum = "",
  Keyword = "󰌋",
  Snippet = "",
  Color = "󰏘",
  File = "󰈙",
  Reference = "󰈇",
  Folder = "󰉋",
  EnumMember = "",
  Constant = "󰏿",
  Struct = "󰙅",
  Event = "",
  Operator = "󰆕",
  TypeParameter = "",
}

local function render_menu()
  if not context.win or not api.nvim_win_is_valid(context.win)
      or not context.buf or not api.nvim_buf_is_valid(context.buf) then
    return
  end

  local lines = {}
  local hl_commands = {}

  local config = context.config
  local sym_w = config.window.symbol_width
  local lbl_w = config.window.label_width
  local det_w = config.window.detail_width
  local content_width = 0
  for i, item in ipairs(context.items) do
    local kind = lsp.protocol.CompletionItemKind[item.kind]
    local label = item.label or ''
    local symbol = SYMBOLS[kind] or ''
    local detail = item.detail or ''
    local menu_item = {
      symbol = symbol,
      label = label,
      detail = detail,
      symbol_width = sym_w,
      label_width = lbl_w,
      detail_width = det_w,
    }
    local line = paw.format_completion_item(menu_item)
    content_width = math.max(content_width, fn.strdisplaywidth(line))

    table.insert(lines, line)
    local line_len = #line
    local sym_end = fn.byteidx(line, 1 + sym_w)
    if sym_end < 0 then sym_end = line_len end
    local lbl_start = fn.byteidx(line, 1 + sym_w + 2)
    if lbl_start < 0 then lbl_start = line_len end
    local lbl_end = fn.byteidx(line, 1 + sym_w + 2 + lbl_w)
    if lbl_end < 0 then lbl_end = line_len end
    local det_start = fn.byteidx(line, 1 + sym_w + 2 + lbl_w + 1)
    if det_start < 0 then det_start = line_len end

    -- Symbol highlighting
    table.insert(hl_commands, {
      group = 'PawItemKind' .. (kind or 'Text'),
      line = i - 1,
      col_start = 0,
      col_end = sym_end,
    })

    -- Label highlighting
    table.insert(hl_commands, {
      group = 'Normal',
      line = i - 1,
      col_start = lbl_start,
      col_end = lbl_end,
    })

    -- Detail highlighting
    table.insert(hl_commands, {
      group = 'Comment',
      line = i - 1,
      col_start = det_start,
      col_end = line_len,
    })
  end

  if content_width > 0 then
    local layout = compute_popup_layout(#context.items, content_width)
    context.layout = layout
    api.nvim_win_set_config(context.win, {
      relative = config.window.relative,
      anchor = layout.anchor,
      row = layout.row,
      col = layout.col,
      width = layout.width,
      height = layout.height,
    })
  end
  api.nvim_buf_set_lines(context.buf, 0, -1, false, lines)
  api.nvim_buf_clear_namespace(context.buf, context.ns_id, 0, -1)

  -- Create missing highlight groups
  for _, kind_name in pairs(lsp.protocol.CompletionItemKind) do
    if type(kind_name) == 'string' then
      local hl_name = 'PawItemKind' .. kind_name
      if fn.hlexists(hl_name) == 0 then
        local base_hl = hl_groups[lsp.protocol.CompletionItemKind[kind_name]] or 'Normal'
        api.nvim_set_hl(0, hl_name, { link = base_hl })
      end
    end
  end

  for _, hl in ipairs(hl_commands) do
    vim.hl.range(
      context.buf,
      context.ns_id,
      hl.group,
      { hl.line, hl.col_start },
      { hl.line, hl.col_end }
    )
  end

  api.nvim_win_set_cursor(context.win, { context.selected_idx, 0 })

  if context.items ~= nil then
    local current_item = context.items[context.selected_idx]
    if current_item then
      create_preview_window(current_item)
    end
  end
end

local function select_item(idx, depth)
  local total = #context.items
  if total == 0 or (depth or 0) >= total then
    return
  end

  if idx < 1 then
    idx = total
  elseif idx > total then
    idx = 1
  end

  if context.items[idx] and (context.items[idx].type == 'separator' or context.items[idx].type == 'title') then
    if idx > context.selected_idx then
      return select_item(idx + 1, (depth or 0) + 1)
    else
      return select_item(idx - 1, (depth or 0) + 1)
    end
  end

  if context.on_preview and context.items[idx] then
    vim.schedule(function()
      context.on_preview(context.items[idx], idx)
    end)
  end

  context.selected_idx = idx
  vim.schedule(function()
    render_menu()
  end)
end

local function move_up()
  select_item(context.selected_idx - 1)
end

local function move_down()
  select_item(context.selected_idx + 1)
end

local function handle_select()
  local selected_item = context.items[context.selected_idx]

  vim.schedule(function()
    M.close()
    if context.on_select and selected_item and selected_item.type ~= 'separator' and selected_item.type ~= 'title' then
      context.on_select(selected_item, context.selected_idx)
    end
  end)
end

local function same_pos(p1, p2)
  return p1[1] == p2[1] and p1[2] == p2[2]
end

local function setup_keymaps()
  local current_buf = api.nvim_get_current_buf()
  local setup_pos = api.nvim_win_get_cursor(0)

  local config = context.config
  api.nvim_buf_set_keymap(current_buf, 'i', config.keymap.up, '', {
    noremap = true,
    silent = true,
    callback = function()
      if context.win and api.nvim_win_is_valid(context.win) then
        move_up()
        return ''
      else
        return api.nvim_replace_termcodes(config.keymap.up, true, true, true)
      end
    end,
    expr = true
  })

  api.nvim_buf_set_keymap(current_buf, 'i', config.keymap.down, '', {
    noremap = true,
    silent = true,
    callback = function()
      if context.win and api.nvim_win_is_valid(context.win) then
        move_down()
        return ''
      else
        return api.nvim_replace_termcodes(config.keymap.down, true, true, true)
      end
    end,
    expr = true
  })

  api.nvim_buf_set_keymap(current_buf, 'i', config.keymap.select, '', {
    noremap = true,
    silent = true,
    callback = function()
      local current_pos = api.nvim_win_get_cursor(0)
      if context.win and api.nvim_win_is_valid(context.win) and same_pos(current_pos, setup_pos) then
        handle_select()
        return ''
      else
        return api.nvim_replace_termcodes(config.keymap.select, true, true, true)
      end
    end,
    expr = true
  })

  api.nvim_buf_set_keymap(current_buf, 'i', config.keymap.close, '', {
    noremap = true,
    silent = true,
    callback = function()
      if context.win and api.nvim_win_is_valid(context.win) then
        vim.schedule(function()
          M.close()
        end)
        return ''
      else
        return api.nvim_replace_termcodes(config.keymap.close, true, true, true)
      end
    end,
    expr = true
  })

  context.source_buf = current_buf
end

local function cleanup_keymaps()
  if context.source_buf and api.nvim_buf_is_valid(context.source_buf) then
    pcall(api.nvim_buf_del_keymap, context.source_buf, 'i', context.config.keymap.up)
    pcall(api.nvim_buf_del_keymap, context.source_buf, 'i', context.config.keymap.down)
    pcall(api.nvim_buf_del_keymap, context.source_buf, 'i', context.config.keymap.select)
    pcall(api.nvim_buf_del_keymap, context.source_buf, 'i', context.config.keymap.close)
  end
end

local function setup_autocommands()
  local group = api.nvim_create_augroup('PopupMenu', { clear = true })

  api.nvim_create_autocmd({ 'InsertLeave' }, {
    group = group,
    buffer = context.source_buf,
    callback = function()
      if context.win and api.nvim_win_is_valid(context.win) then
        vim.schedule(function()
          M.close()
        end)
      end
    end
  })
end

function M.open(items, opt)
  M.close()

  if #items == 0 then
    return
  end

  opt = opt or {}
  local config = vim.tbl_deep_extend('force', {}, context.config, opt.config or {})
  context.items = items
  context.on_select = opt.on_select
  context.on_preview = opt.on_preview
  context.config = config
  context.selected_idx = 1
  while context.items[context.selected_idx] and (context.items[context.selected_idx].type == 'separator' or context.items[context.selected_idx].type == 'title') do
    context.selected_idx = context.selected_idx + 1
  end

  context.buf, context.win = create_popup()

  if api.nvim_get_mode().mode ~= 'i' then
    vim.cmd('startinsert')
  end

  render_menu()

  setup_keymaps()
  setup_autocommands()

  return context.buf, context.win
end

function M.update_items(items, opt)
  if not M.is_opened() then
    return M.open(items, opt)
  end

  if #items == 0 then
    M.close()
    return
  end

  opt = opt or {}
  context.items = items
  if opt.on_select ~= nil then
    context.on_select = opt.on_select
  end
  if opt.on_preview ~= nil then
    context.on_preview = opt.on_preview
  end
  if context.selected_idx > #items then
    context.selected_idx = #items
  end
  if context.selected_idx < 1 then
    context.selected_idx = 1
  end

  render_menu()
  return context.buf, context.win
end

function M.close()
  if context.win and api.nvim_win_is_valid(context.win) then
    api.nvim_win_close(context.win, true)
    context.win = nil
    context.buf = nil
  end

  if context.preview_win and api.nvim_win_is_valid(context.preview_win) then
    api.nvim_win_close(context.preview_win, true)
    context.preview_win = nil
    context.preview_buf = nil
  end

  cleanup_keymaps()

  pcall(api.nvim_del_augroup_by_name, 'PopupMenu')
end

function M.setup(user_config)
  context.config = vim.tbl_deep_extend('force', {}, default_config, user_config or {})
  return M
end

function M.select(idx)
  if context.buf and api.nvim_buf_is_valid(context.buf) then
    select_item(idx)
  end
end

M.is_opened = function()
  return context.win ~= nil and api.nvim_win_is_valid(context.win)
end

M.refresh_preview = function()
  if M.is_opened() then
    vim.schedule(function()
      local current_item = context.items[context.selected_idx]
      if current_item then
        create_preview_window(current_item)
      end
    end)
  end
end

return M
