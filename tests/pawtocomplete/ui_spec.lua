local menu = require('pawtocomplete.completion_menu')
local api = vim.api

describe('completion_menu', function()
  before_each(function()
    menu.setup()
  end)

  after_each(function()
    menu.close()
  end)

  it('opens and closes the menu', function()
    local items = {
      { label = 'item1', kind = 1, cost = 0 },
      { label = 'item2', kind = 1, cost = 0 },
    }
    local buf, win = menu.open(items, {})

    assert.is_not_nil(buf)
    assert.is_not_nil(win)
    assert.is_true(api.nvim_win_is_valid(win))
    assert.is_true(menu.is_opened())

    menu.close()
    assert.is_false(menu.is_opened())
  end)

  it('can navigate the menu', function()
    local items = {
      { label = 'item1', kind = 1, cost = 0 },
      { label = 'item2', kind = 1, cost = 0 },
      { label = 'item3', kind = 1, cost = 0 },
    }
    menu.open(items, {})

    local win = nil
    for _, w in ipairs(api.nvim_list_wins()) do
      if api.nvim_win_get_config(w).relative ~= "" then
        win = w
        break
      end
    end
    assert.is_not_nil(win)

    local pos = api.nvim_win_get_cursor(win)
    assert.are.equal(1, pos[1])

    menu.select(2)
  end)

  it('handles empty items', function()
    local buf, win = menu.open({}, {})
    assert.is_nil(buf)
    assert.is_nil(win)
    assert.is_false(menu.is_opened())
  end)

  it('handles items with documentation', function()
    local items = {
      { label = 'item1', kind = 1, cost = 0, documentation = 'Some documentation' },
      { label = 'item2', kind = 1, cost = 0, documentation = { value = 'Markdown documentation' } },
    }
    local buf, win = menu.open(items, {})
    assert.is_not_nil(buf)
    assert.is_not_nil(win)
    assert.is_true(api.nvim_win_is_valid(win))
    assert.is_true(menu.is_opened())
  end)

  it('update_items updates items while preserving menu window and selection', function()
    local items = {
      { label = 'item1', kind = 1, cost = 0 },
      { label = 'item2', kind = 1, cost = 1 },
      { label = 'item3', kind = 1, cost = 2 },
    }
    local _, win1 = menu.open(items, {})
    menu.select(2)
    vim.wait(20, function() return false end)

    local _, win2 = menu.update_items({
      { label = 'item1', kind = 1, cost = 0 },
      { label = 'item2', kind = 1, cost = 0.5 },
      { label = 'item3', kind = 1, cost = 1 },
      { label = 'item4', kind = 1, cost = 2 },
    }, {})

    assert.are.equal(win1, win2)
    assert.is_true(menu.is_opened())
    assert.are.equal(4, api.nvim_win_get_height(win2))
  end)

  it('positions preview to the right by default and flips above/left near edges', function()
    local orig_cols, orig_lines = vim.o.columns, vim.o.lines
    vim.o.columns = 160
    vim.o.lines = 40

    local bufnr = api.nvim_create_buf(false, true)
    api.nvim_win_set_buf(0, bufnr)

    local items = {
      { label = 'alpha', kind = 1, cost = 0, documentation = 'doc1' },
      { label = 'beta', kind = 1, cost = 1 },
    }

    local _, win = menu.open(items, {})
    assert.are.equal(2, api.nvim_win_get_height(win))
    local mpos = api.nvim_win_get_position(win)
    local mw = api.nvim_win_get_width(win)
    local pwin
    for _, w in ipairs(api.nvim_list_wins()) do
      if w ~= win and api.nvim_win_get_config(w).relative ~= '' then
        pwin = w
      end
    end
    assert.is_not_nil(pwin)
    local ppos = api.nvim_win_get_position(pwin)
    assert.are.equal(mpos[1], ppos[1])
    assert.are.equal(mpos[2] + mw + 2, ppos[2])
    menu.close()

    local lines = {}
    for i = 1, vim.o.lines do
      lines[i] = string.rep('x', vim.o.columns - 5)
    end
    api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
    api.nvim_win_set_cursor(0, { vim.o.lines - 2, vim.o.columns - 6 })

    local _, win2 = menu.open(items, {})
    local cfg2 = api.nvim_win_get_config(win2)
    assert.are.equal('SW', cfg2.anchor)
    local pwin2
    for _, w in ipairs(api.nvim_list_wins()) do
      if w ~= win2 and api.nvim_win_get_config(w).relative ~= '' then
        pwin2 = w
      end
    end
    assert.is_not_nil(pwin2)
    local pcfg2 = api.nvim_win_get_config(pwin2)
    assert.are.equal('editor', pcfg2.relative)
    assert.is_true(pcfg2.col < cfg2.col)
    menu.close()

    api.nvim_buf_delete(bufnr, { force = true })
    vim.o.columns = orig_cols
    vim.o.lines = orig_lines
  end)

  it('hides preview window when width is below preview_min_width', function()
    local orig_cols = vim.o.columns
    vim.o.columns = 18

    local items = {
      { label = 'alpha', kind = 1, cost = 0, documentation = 'doc1' },
    }
    local _, win = menu.open(items, {})
    assert.is_not_nil(win)

    local pwin
    for _, w in ipairs(api.nvim_list_wins()) do
      if w ~= win and api.nvim_win_get_config(w).relative ~= '' then
        pwin = w
      end
    end
    assert.is_nil(pwin)

    menu.close()
    vim.o.columns = orig_cols
  end)
end)
