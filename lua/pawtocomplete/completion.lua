local api = vim.api
local lsp = vim.lsp
local fn = vim.fn

local M = {}

local config = require('pawtocomplete.config').get_config()
local util = require('pawtocomplete.util')
local paw = require('pawtocomplete.paw')
local popup_menu = require('pawtocomplete.completion_menu')

popup_menu.setup()

local context = {
  request_ids = {},
  preview_id = nil,
  ns_id = api.nvim_create_namespace("pawtocomplete.completion"),
}

local resolved_items = setmetatable({}, { __mode = 'k' })

local function find_completion_base_word(start)
  if start <= 0 then
    return nil
  else
    local line = api.nvim_get_current_line()
    local col = api.nvim_win_get_cursor(0)[2]
    return string.sub(line, start, col)
  end
end

local function get_col_from_item(item)
  local keys = { 'range', 'insert', 'replace' }
  for _, key in pairs(keys) do
    local character = paw.table_get(item, { 'textEdit', key, 'start', 'character' })
    if character then
      return character
    end
  end
  return nil
end

local function extmark_at_cursor(item)
  -- local text = item.insertText or item.label
  local text = item.filterText or item.insertText or item.label
  local bufnr = api.nvim_get_current_buf()
  local row = api.nvim_win_get_cursor(0)[1]
  local col = get_col_from_item(item)
  if not col then
    return
  end

  if context.preview_id then
    api.nvim_buf_del_extmark(bufnr, context.ns_id, context.preview_id)
    context.preview_id = nil
  end

  context.preview_id = api.nvim_buf_set_extmark(bufnr, context.ns_id, row - 1, col, {
    virt_text = { { text, "Normal" } },
    virt_text_pos = 'overlay',
    priority = 10,
  })

  api.nvim_create_autocmd({ 'CursorMoved', 'CursorMovedI', 'InsertLeavePre' }, {
    buffer = bufnr,
    callback = function()
      if context.preview_id then
        api.nvim_buf_del_extmark(bufnr, context.ns_id, context.preview_id)
        context.preview_id = nil
        api.nvim_command('redraw')
      end
    end,
    once = true,
  })
end

local function parse_completion_edit(edit)
  if not edit then
    return nil
  end

  local range = edit.insert or edit.replace or edit.range
  if not range or not range.start then
    return nil
  end

  local end_range = range['end']

  return {
    range = range,
    line = range.start.line + 1, -- Convert 0-indexed LSP line to 1-indexed Neovim line
    character = range.start.character,
    end_line = end_range and end_range.line and (end_range.line + 1) or nil,
    end_character = end_range and end_range.character or nil,
    newText = edit.newText or "",
  }
end

local function get_client_offset_encoding(item)
  if item.clientId then
    local client = lsp.get_client_by_id(item.clientId)
    if client and client.offset_encoding then
      return client.offset_encoding
    end
  end
  return 'utf-16'
end

local function char_to_byte_col(line_str, char_col, offset_encoding)
  if offset_encoding == 'utf-8' or char_col <= 0 then
    return char_col
  end
  return vim.str_byteindex(line_str, offset_encoding, char_col, false)
end

local function apply_text_edit(item)
  local text_edit = paw.table_get(item, { 'textEdit' })
  local parsed = parse_completion_edit(text_edit)
  if not parsed then
    return
  end

  local cursor = api.nvim_win_get_cursor(0)
  if parsed.line ~= cursor[1] then
    return
  end

  local bufnr = api.nvim_get_current_buf()
  local offset_encoding = get_client_offset_encoding(item)
  local is_snippet = item.insertTextFormat == 2 -- 2 = Snippet format in LSP specs
  local additional_edits = item.additionalTextEdits

  if is_snippet then
    local current_line = api.nvim_buf_get_lines(bufnr, parsed.line - 1, parsed.line, false)[1] or ''
    local start_byte = char_to_byte_col(current_line, parsed.character, offset_encoding)
    local end_byte = cursor[2]
    if parsed.end_character and (not parsed.end_line or parsed.end_line == parsed.line) then
      end_byte = char_to_byte_col(current_line, parsed.end_character, offset_encoding)
    end
    if end_byte < start_byte then
      end_byte = start_byte
    end

    if additional_edits and #additional_edits > 0 then
      local mark_id = api.nvim_buf_set_extmark(bufnr, context.ns_id, parsed.line - 1, start_byte, {
        right_gravity = true,
      })
      lsp.util.apply_text_edits(additional_edits, bufnr, offset_encoding)
      local mark_pos = api.nvim_buf_get_extmark_by_id(bufnr, context.ns_id, mark_id, {})
      api.nvim_buf_del_extmark(bufnr, context.ns_id, mark_id)
      if #mark_pos == 2 then
        local col_delta = mark_pos[2] - start_byte
        parsed.line = mark_pos[1] + 1
        start_byte = mark_pos[2]
        end_byte = end_byte + col_delta
      end
      current_line = api.nvim_buf_get_lines(bufnr, parsed.line - 1, parsed.line, false)[1] or ''
    end

    local before = current_line:sub(1, start_byte)
    local after = current_line:sub(end_byte + 1)

    local orig_ve = vim.o.virtualedit
    vim.o.virtualedit = 'onemore'
    api.nvim_buf_set_lines(bufnr, parsed.line - 1, parsed.line, false, { before .. after })
    api.nvim_win_set_cursor(0, { parsed.line, start_byte })
    local ok, err = pcall(vim.snippet.expand, parsed.newText)
    vim.o.virtualedit = orig_ve
    if not ok then
      vim.notify('[pawtocomplete] snippet expand failed: ' .. tostring(err), vim.log.levels.WARN)
    end
  else
    local normalized_edit = {
      range = parsed.range,
      newText = parsed.newText,
    }
    local edits = { normalized_edit }
    local mark_id
    if additional_edits and #additional_edits > 0 then
      vim.list_extend(edits, additional_edits)
      local end_line = parsed.end_line or parsed.line
      local end_line_str = api.nvim_buf_get_lines(bufnr, end_line - 1, end_line, false)[1] or ''
      local end_col = char_to_byte_col(end_line_str, parsed.end_character or parsed.character, offset_encoding)
      mark_id = api.nvim_buf_set_extmark(bufnr, context.ns_id, end_line - 1, end_col, {
        right_gravity = true,
      })
    end

    lsp.util.apply_text_edits(edits, bufnr, offset_encoding)
    if mark_id then
      local mark_pos = api.nvim_buf_get_extmark_by_id(bufnr, context.ns_id, mark_id, {})
      api.nvim_buf_del_extmark(bufnr, context.ns_id, mark_id)
      if #parsed.newText > 0 and #mark_pos == 2 then
        api.nvim_win_set_cursor(0, { mark_pos[1] + 1, mark_pos[2] })
      end
    elseif #parsed.newText > 0 then
      local line_str = api.nvim_buf_get_lines(bufnr, parsed.line - 1, parsed.line, false)[1] or ''
      local start_byte = char_to_byte_col(line_str, parsed.character, offset_encoding)
      api.nvim_win_set_cursor(0, { parsed.line, start_byte + #parsed.newText })
    end
  end
end

M.apply_text_edit = apply_text_edit

local function make_resolve_params(item)
  local params = {}
  for k, v in pairs(item) do
    if k ~= 'clientId' and k ~= 'cost' then
      params[k] = v
    end
  end
  return params
end

local incomplete_cache = {}

M.show_completion = function(start, cache_col)
  local base_word = find_completion_base_word(start + 1)
  if not base_word then
    base_word = ''
  end
  local pos = api.nvim_win_get_cursor(0)

  local option = {
    keyword = base_word,
    insert_cost = config.completion.insert_cost,
    delete_cost = config.completion.delete_cost,
    substitude_cost = config.completion.substitude_cost,
    max_cost = config.completion.max_cost,
  }
  local bufnr = api.nvim_get_current_buf()
  local key_col = cache_col or pos[2]
  local items = paw.get_completion_items(bufnr, pos[1], key_col, start + 1, option, pos[2])
  if fn.mode() == 'i' and #items > 0 then
    paw.interact()
    local callbacks = {
      on_select = function(selected_item, _)
        apply_text_edit(selected_item)
      end,
      on_preview = function(item, _)
        extmark_at_cursor(item)
        if not resolved_items[item] and not item.documentation then
          local client = lsp.get_client_by_id(item.clientId)
          if client and paw.table_get(client, { 'server_capabilities', 'completionProvider', 'resolveProvider' }) then
            resolved_items[item] = true
            local handler = function(err, resolved_item)
              if err then
                resolved_items[item] = nil
                return
              end
              if resolved_item then
                for k, v in pairs(resolved_item) do
                  if k ~= 'clientId' and k ~= 'cost' then
                    item[k] = v
                  end
                end
                popup_menu.refresh_preview()
              end
            end
            client:request('completionItem/resolve', make_resolve_params(item), handler, 0)
          end
        end
      end,
    }
    if popup_menu.is_opened() and popup_menu.update_items then
      popup_menu.update_items(items, callbacks)
    else
      popup_menu.open(items, callbacks)
    end
  elseif #items == 0 then
    popup_menu.close()
  end
end

local function lsp_completion_request(client, bufnr, callback)
  local prev_request_id = context.request_ids[client.id]
  if prev_request_id then
    context.request_ids[client.id] = nil
    if client.requests and client.requests[prev_request_id] then
      client:cancel_request(prev_request_id)
    end
  end

  local offset_encoding = client.offset_encoding or 'utf-16'
  local params = lsp.util.make_position_params(0, offset_encoding)
  local req_id
  local handler = function(err, client_result, _)
    if context.request_ids[client.id] == req_id then
      context.request_ids[client.id] = nil
    end
    if not err and client_result then
      local items = paw.table_get(client_result, { 'items' }) or client_result
      local is_incomplete = paw.table_get(client_result, { 'isIncomplete' }) == true
      if items then
        callback(items, is_incomplete)
      end
    end
  end

  local result, request_id = client:request('textDocument/completion', params, handler, bufnr)
  if result then
    req_id = request_id
    context.request_ids[client.id] = request_id
  end
end

local function can_trigger_completion(bufnr)
  local valid = api.nvim_buf_is_valid(bufnr)
  if not valid then
    return false
  end

  local modifiable = api.nvim_get_option_value('modifiable', { buf = bufnr })
  if not modifiable then
    return false
  end

  local buftype = api.nvim_get_option_value('buftype', { buf = bufnr })
  if buftype == 'nofile' or buftype == 'prompt' or buftype == 'terminal' then
    return false
  end

  local clients = vim.lsp.get_clients({ bufnr = bufnr })
  if #clients == 0 then
    return false
  end
  return true
end

M.trigger_completion = util.debounce(function(bufnr)
  if not can_trigger_completion(bufnr) or fn.mode() ~= 'i' then
    return
  end

  local clients = lsp.get_clients({ bufnr = bufnr })

  local current_line = api.nvim_get_current_line()
  local cursor = api.nvim_win_get_cursor(0)
  local line = cursor[1]
  local col = cursor[2]
  local line_to_cursor = current_line:sub(1, col)

  local start = -1
  for _, client in pairs(clients) do
    local s = paw.get_completion_start(client, line_to_cursor)
    start = math.max(start, s)
  end

  local result = paw.find_last_word_index(line_to_cursor)
  if result ~= nil then
    -- the result is 0-index based
    start = math.max(start, result)
  end

  if start < 0 or start > col then
    popup_menu.close()
    return
  end

  local cache_key = string.format('%d:%d:%d', bufnr, line, start)
  if paw.has_cache(bufnr, line, start) and not incomplete_cache[cache_key] then
    M.show_completion(start, start)
    return
  end

  popup_menu.close()
  if incomplete_cache[cache_key] then
    paw.clear_completion_items()
    incomplete_cache[cache_key] = nil
  end

  for _, client in pairs(clients) do
    if paw.table_get(client, { 'server_capabilities', 'completionProvider' }) then
      lsp_completion_request(client, bufnr, function(items, is_incomplete)
        if not api.nvim_buf_is_valid(bufnr) or api.nvim_get_current_buf() ~= bufnr or fn.mode() ~= 'i' then
          return
        end
        local cur_pos = api.nvim_win_get_cursor(0)
        if cur_pos[1] ~= line or cur_pos[2] < start then
          return
        end
        if is_incomplete then
          incomplete_cache[cache_key] = true
        end
        paw.insert_items(items, client.id, bufnr, line, start)
        M.show_completion(start, start)
      end)
    end
  end
end, config.completion.delay)

M.stop_completion = function()
  for client_id, request_id in pairs(context.request_ids) do
    local client = lsp.get_client_by_id(client_id)
    if client and request_id then
      if client.requests and client.requests[request_id] then
        client:cancel_request(request_id)
      end
      context.request_ids[client_id] = nil
    end
  end
  popup_menu.close()
  incomplete_cache = {}
  paw.clear_completion_items()
end

M.auto_complete = function()
  local bufnr = api.nvim_get_current_buf()
  M.trigger_completion(bufnr)
end

M.setup = function()
  popup_menu.setup(config.completion)

  api.nvim_create_autocmd({ 'TextChangedI' }, {
    callback = M.auto_complete
  })

  api.nvim_create_autocmd({ 'InsertLeavePre' }, {
    callback = function()
      M.stop_completion()
    end
  })

  api.nvim_create_autocmd({ 'BufWritePost' }, {
    callback = function()
      incomplete_cache = {}
      paw.clear_completion_items()
    end
  })

  local trigger_key = config.completion.trigger_keymap or '<C-Space>'
  if trigger_key and trigger_key ~= '' then
    api.nvim_set_keymap('i', trigger_key, '', {
      noremap = true,
      silent = true,
      callback = M.auto_complete,
    })
  end
end

return M
