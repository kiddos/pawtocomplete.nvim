local api = vim.api
local config = require('pawtocomplete.config')
config.merge_option({ signature = { delay = 10, min_width = 80 } })
local signature = require('pawtocomplete.signature')

describe('signature', function()
  local bufnr
  local orig_get_clients
  local orig_mode
  local orig_columns
  local orig_lines

  before_each(function()
    bufnr = api.nvim_create_buf(false, true)
    api.nvim_buf_set_option(bufnr, 'buftype', '')
    api.nvim_buf_set_option(bufnr, 'modifiable', true)
    api.nvim_buf_set_option(bufnr, 'filetype', 'lua')
    api.nvim_win_set_buf(0, bufnr)

    orig_get_clients = vim.lsp.get_clients
    orig_mode = vim.fn.mode
    orig_columns = vim.o.columns
    orig_lines = vim.o.lines
    vim.cmd('set columns=120 lines=40')
    pcall(api.nvim_win_set_width, 0, 120)
  end)

  after_each(function()
    signature.stop_signature()
    vim.lsp.get_clients = orig_get_clients
    vim.fn.mode = orig_mode
    vim.o.columns = orig_columns
    vim.o.lines = orig_lines
    if api.nvim_buf_is_valid(bufnr) then
      api.nvim_buf_delete(bufnr, { force = true })
    end
  end)

  local function count_floating_wins()
    local wins = {}
    for _, w in ipairs(api.nvim_list_wins()) do
      if api.nvim_win_get_config(w).relative ~= '' then
        table.insert(wins, w)
      end
    end
    return wins
  end

  local function setup_mock_client(sig_response)
    vim.fn.mode = function()
      return 'i'
    end
    local fake_client = {
      id = 42,
      offset_encoding = 'utf-16',
      server_capabilities = {
        signatureHelpProvider = {
          triggerCharacters = { '(', ',' },
        },
      },
      requests = {},
      request = function(_, _, _, handler, _)
        handler(nil, sig_response)
        return true, 1
      end,
      cancel_request = function() end,
    }
    vim.lsp.get_clients = function()
      return { fake_client }
    end
  end

  it('shows signature window and highlights active parameter when buffer width >= min_width', function()
    api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'foo(' })
    api.nvim_win_set_cursor(0, { 1, 4 })

    setup_mock_client({
      activeParameter = 0,
      signatures = {
        {
          label = 'foo(a: number, b: string)',
          documentation = { kind = 'markdown', value = 'Test docs' },
          parameters = {
            { label = 'a: number' },
            { label = 'b: string' },
          },
        },
      },
    })

    signature.auto_signature()
    local opened = vim.wait(1000, function()
      return #count_floating_wins() > 0
    end)

    local float_wins = count_floating_wins()
    assert.is_true(opened)
    assert.are.equal(1, #float_wins)

    local float_buf = api.nvim_win_get_buf(float_wins[1])
    local ns = api.nvim_get_namespaces()['pawtocomplete.signature_hl']
    assert.is_not_nil(ns)
    local marks = api.nvim_buf_get_extmarks(float_buf, ns, 0, -1, { details = true })
    assert.is_true(#marks > 0)
    assert.are.equal('LspSignatureActiveParameter', marks[1][4].hl_group)
  end)

  it('does not show signature window when buffer width < min_width', function()
    vim.cmd('set columns=60')
    pcall(api.nvim_win_set_width, 0, 60)
    api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'foo(' })
    api.nvim_win_set_cursor(0, { 1, 4 })

    setup_mock_client({
      activeParameter = 0,
      signatures = {
        {
          label = 'foo(a: number)',
          parameters = { { label = 'a: number' } },
        },
      },
    })

    signature.auto_signature()
    vim.wait(300, function() return false end)

    assert.are.equal(0, #count_floating_wins())
  end)

  it('closes signature window when server returns empty signatures', function()
    api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'foo(' })
    api.nvim_win_set_cursor(0, { 1, 4 })

    setup_mock_client({
      signatures = {
        { label = 'foo(a: number)', parameters = { { label = 'a: number' } } },
      },
    })

    signature.auto_signature()
    local opened = vim.wait(1000, function()
      return #count_floating_wins() > 0
    end)
    assert.is_true(opened)
    assert.are.equal(1, #count_floating_wins())

    setup_mock_client({ signatures = {} })
    signature.auto_signature()
    local closed = vim.wait(1000, function()
      return #count_floating_wins() == 0
    end)
    assert.is_true(closed)
    assert.are.equal(0, #count_floating_wins())
  end)
end)
