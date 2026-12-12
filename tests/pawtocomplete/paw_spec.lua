local paw = require('pawtocomplete.paw')

local function generate_random_string(length)
  local characters = " abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
  local result = ""

  for i = 1, length do
      local random_index = math.random(1, #characters)
      result = result .. characters:sub(random_index, random_index)
  end
  return result
end

local function str_trim(s)
  return string.gsub(s, "^%s*(.-)%s*$", "%1")
end

local function trim_long_text(text, width)
  text = str_trim(text)
  if #text > width then
    return string.sub(text, 1, width + 1) .. '...'
  end
  return text
end

local function is_whitespace(s)
  if type(s) == 'string' then return s:find('^%s*$') end
  if type(s) == 'table' then
    for _, val in pairs(s) do
      if not is_whitespace(val) then return false end
    end
    return true
  end
  return false
end

local function table_get(t, id)
  if type(id) ~= 'table' then return table_get(t, { id }) end
  local success, res = true, t
  for _, i in ipairs(id) do
    success, res = pcall(function() return res[i] end)
    if not success or res == nil then return end
  end
  return res
end


describe('paw', function()
  it('functions', function()
    print(vim.inspect(paw))
  end)

  it('trim_long_text', function()
    assert(paw.trim_long_text('text', 20) == 'text')
    assert(paw.trim_long_text('the quick brown fox jumps over the lazy dog', 20) == 'the quick brown fox ...')
  end)

  it('benchmark trim_long_text', function()
    local start = os.clock()
    local result = {}
    for i = 1,10000 do
      local text = generate_random_string(100)
      table.insert(result, paw.trim_long_text(text, 20))
    end
    local fin = os.clock() - start
    print('cpp implementation:', fin)

    start = os.clock()
    result = {}
    for i = 1,10000 do
      local text = generate_random_string(100)
      table.insert(result, trim_long_text(text, 20))
    end
    fin = os.clock() - start
    print('lua implementation:', fin)
  end)

  it('table_get', function()
    local data = {
      key1 = {
        key2 = {
          str_data = 'text',
          int_data = 123,
          key3 = {
            bool_data = false,
          }
        }
      }
    }
    assert(paw.table_get(data, { 'key1', 'key2', 'str_data' }) == 'text')
    assert(paw.table_get(data, { 'key1', 'key2', 'str_data' }) == 'text')
    assert(paw.table_get(data, { 'key1', 'key2', 'int_data' }) == 123)
    assert(paw.table_get(data, { 'key1', 'key2', 'key3', 'bool_data' }) == false)
    assert(type(paw.table_get(data, { 'key1', 'key2', 'key3' })) == 'table')
  end)

  it('benchmark table_get', function()
    local data = {
      key1 = {
        key2 = {
          str_data = 'text',
          int_data = 123,
          key3 = {
            bool_data = false,
          }
        }
      }
    }

    local start = os.clock()
    for i = 1,100000 do
      paw.table_get(data, { 'key1', 'key2', 'str_data' })
    end
    local fin = os.clock() - start
    print('cpp implementation:', fin)

    start = os.clock()
    for i = 1,100000 do
      table_get(data, { 'key1', 'key2', 'str_data' })
    end
    fin = os.clock() - start
    print('lua implementation:', fin)
  end)

  it('benchmark is_whitespace', function()
    local data = ''
    local start = os.clock()
    for i = 1,100000 do
      paw.is_whitespace(data)
    end
    local fin = os.clock() - start
    print('cpp implementation:', fin)

    start = os.clock()
    for i = 1,100000 do
      is_whitespace(data)
    end
    fin = os.clock() - start
    print('lua implementation:', fin)
  end)

  it('benchmark is_whitespace multiple spaces', function()
    local data = { '', '', '' }
    local start = os.clock()
    for i = 1,100000 do
      paw.is_whitespace(data)
    end
    local fin = os.clock() - start
    print('cpp implementation:', fin)

    start = os.clock()
    for i = 1,100000 do
      is_whitespace(data)
    end
    fin = os.clock() - start
    print('lua implementation:', fin)
  end)

  it('filter_and_sort', function()
    paw.clear_completion_items()
    local completion_items = {
      {
        label = 'text',
        kind = 1,
        detail = 'detail1',
      },
      {
        label = 'foo',
        kind = 2,
        detail = 'detail2',
        textEdit = {
          range = {
            start = {
              line = 1,
              character = 2,
            },
            ["end"] = {
              line = 3,
              character = 10,
            },
          },
        },
      },
      {
        label = 'bar',
        kind = 3,
        detail = 'detail3',
      },
    }

    local client_id = 1
    local bufnr = 1
    local line = 1
    local start = 1
    local col = 2
    paw.insert_items(completion_items, client_id, bufnr, line, col)

    local option = {
      keyword = 'f',
      insert_cost = 1,
      delete_cost = 1,
      substitude_cost = 2,
      max_cost = 2.5,
    }
    local output = paw.get_completion_items(bufnr, line, col, start, option)
    assert(#output == 1)

    local item = output[1]
    assert(item.label == 'foo')
    assert(item.cost == 0)
    assert(item.kind == 2)
    assert(item.detail == 'detail2')
    assert(item.textEdit ~= nil)
    assert(item.textEdit.range.start.line == 1)
    assert(item.textEdit.range.start.character == 2)
    assert(item.textEdit.range['end'].line == 3)
    assert(item.textEdit.range['end'].character == 2)
  end)

  it('find_last_word_index', function()
    assert(paw.find_last_word_index('hello world') == 6)
    assert(paw.find_last_word_index('hello world ') == nil)
    assert(paw.find_last_word_index(' helloworld') == 1)
    assert(paw.find_last_word_index('helloworld') == 0)
  end)

  it('find_last_trigger_index', function()
    assert(paw.find_last_trigger_index('hello.world', '.') == 5)
    assert(paw.find_last_trigger_index('hello.world.', '.') == 11)
    assert(paw.find_last_trigger_index('hello world', '.') == nil)
    assert(paw.find_last_trigger_index('hello.', '.') == 5)
  end)

  it('find_trigger_context', function()
    local context = paw.find_trigger_context({ '.' }, 'hello.', 5)
    assert(context.triggerCharacter == '.')
    assert(context.triggerKind == 2)

    context = paw.find_trigger_context({ '.' }, 'hello.world', 5 + 1)
    assert(context == nil)

    assert(paw.find_trigger_context({ '.' }, 'hello.', -1) == nil)
    assert(paw.find_trigger_context({ '.' }, 'hello.', 6) == nil)
    assert(paw.find_trigger_context({ '.' }, 'hello.', 100) == nil)
    assert(paw.find_trigger_context({ '' }, 'hello.', 6) == nil)
  end)

  it('edit_distance decays position weight smoothly', function()
    paw.clear_completion_items()
    local items = {
      { label = 'xabcef', kind = 1 },
      { label = 'xabefc', kind = 1 },
    }
    paw.insert_items(items, 1, 10, 1, 1)

    local option = {
      keyword = 'abef',
      insert_cost = 1,
      delete_cost = 1,
      substitude_cost = 2,
      max_cost = 2.5,
    }
    local output = paw.get_completion_items(10, 1, 1, 1, option)
    assert(#output == 2)
    assert(output[1].label == 'xabefc')
    assert(output[2].label == 'xabcef')
    assert(output[1].cost < output[2].cost)
  end)

  it('longest_common_prefix is case-insensitive', function()
    paw.clear_completion_items()
    local items = {
      { label = 'fXoo', kind = 1 },
      { label = 'FooX', kind = 1 },
    }
    paw.insert_items(items, 1, 11, 1, 1)

    local option = {
      keyword = 'foo',
      insert_cost = 1,
      delete_cost = 1,
      substitude_cost = 2,
      max_cost = 2.5,
    }
    local output = paw.get_completion_items(11, 1, 1, 1, option)
    assert(#output == 2)
    assert(output[1].label == 'FooX')
    assert(output[2].label == 'fXoo')
    assert(output[1].cost < output[2].cost)
  end)

  it('get_stars maps normalized cost [0, 5] to 5..0 stars', function()
    assert(paw.get_stars(0) == '⭐⭐⭐⭐⭐')
    assert(paw.get_stars(1) == '⭐⭐⭐⭐')
    assert(paw.get_stars(2) == '⭐⭐⭐')
    assert(paw.get_stars(3) == '⭐⭐')
    assert(paw.get_stars(4) == '⭐')
    assert(paw.get_stars(5) == '')
    assert(paw.get_stars(-1) == '⭐⭐⭐⭐⭐')
    assert(paw.get_stars(6) == '')
  end)

  it('preserves extra LSP fields across insert_items and get_completion_items', function()
    paw.clear_completion_items()
    local items = {
      {
        label = 'foo',
        kind = 3,
        data = {
          entryNames = { 'foo', 'bar' },
          file = '/tmp/test.ts',
          resolved = false,
          index = 42,
          nullable = vim.NIL,
        },
        documentation = {
          kind = 'markdown',
          value = 'Test documentation',
        },
        additionalTextEdits = {
          {
            range = {
              start = { line = 0, character = 0 },
              ['end'] = { line = 0, character = 0 },
            },
            newText = "import { foo } from './foo'\n",
          },
        },
        tags = { 1 },
      },
    }
    paw.insert_items(items, 7, 12, 1, 2)

    local option = {
      keyword = 'f',
      insert_cost = 1,
      delete_cost = 1,
      substitude_cost = 2,
      max_cost = 2.5,
    }
    local output = paw.get_completion_items(12, 1, 2, 1, option)
    assert(#output == 1)
    local item = output[1]
    assert.are.same(items[1].data, item.data)
    assert.are.same(items[1].documentation, item.documentation)
    assert.are.same(items[1].additionalTextEdits, item.additionalTextEdits)
    assert.are.same(items[1].tags, item.tags)
    assert.are.equal(7, item.clientId)
  end)

  it('cat', function()
    -- The cat emoji is one of these: 🐱, 😺, 😸, 😽, 😼, 😾, 😿
    local emoji = paw.cat_emoji()
    assert(emoji ~= nil)

    paw.interact()
    local emoji2 = paw.cat_emoji()
    assert(emoji2 ~= nil)
  end)

  it('table_get returns nil when intermediate value is not a table', function()
    local data = { a = 'not_a_table' }
    assert.is_nil(paw.table_get(data, { 'a', 'b' }))
    assert.is_nil(paw.table_get('not_a_table', { 'a' }))
  end)

  it('format_completion_item handles nil fields and UTF-8 icons safely', function()
    local line = paw.format_completion_item({
      symbol = '󰉿',
      label = 'héllo_wörld',
      detail = nil,
      symbol_width = 3,
      label_width = 10,
      detail_width = 8,
    })
    assert.is_string(line)
    assert.is_true(vim.fn.strdisplaywidth(line) > 0)
  end)

  it('get_completion_items does not populate cache on miss and filters by max_cost', function()
    paw.clear_completion_items()
    local miss = paw.get_completion_items(99, 1, 1, 1, { keyword = 'a' })
    assert.are.equal(0, #miss)
    assert.is_false(paw.has_cache(99, 1, 1))

    paw.insert_items({
      { label = 'alpha', kind = 1 },
      { label = 'zebra', kind = 1 },
    }, 1, 100, 1, 0)

    local filtered = paw.get_completion_items(100, 1, 0, 1, {
      keyword = 'a',
      insert_cost = 1,
      delete_cost = 1,
      substitude_cost = 2,
      max_cost = 0.9,
    }, 1)
    assert.are.equal(1, #filtered)
    assert.are.equal('alpha', filtered[1].label)
    assert.are.equal(1, filtered[1].textEdit.range['end'].character)
  end)

  it('is_whitespace handles strings, tables, and non-ASCII bytes safely', function()
    assert.is_true(paw.is_whitespace(''))
    assert.is_true(paw.is_whitespace('  \t\n'))
    assert.is_false(paw.is_whitespace('  a '))
    assert.is_false(paw.is_whitespace('é'))
    assert.is_true(paw.is_whitespace({ ' ', '\t' }))
    assert.is_false(paw.is_whitespace({ ' ', 'x' }))
  end)

  it('get_completion_start resolves trigger character offsets', function()
    local client = {
      server_capabilities = {
        completionProvider = {
          triggerCharacters = { '.', ':' },
        },
      },
    }
    assert.are.equal(4, paw.get_completion_start(client, 'foo.bar'))
    assert.are.equal(5, paw.get_completion_start(client, 'foo::bar'))
    assert.are.equal(-1, paw.get_completion_start(client, 'foobar'))
  end)

  it('merges multi-client items and sorts by insertTextFormat and sortText/label', function()
    paw.clear_completion_items()
    paw.insert_items({
      { label = 'beta', kind = 1, sortText = '02' },
      { label = 'snip', kind = 15, insertTextFormat = 2, sortText = '99' },
    }, 1, 101, 1, 0)
    paw.insert_items({
      { label = 'alpha', kind = 1 },
    }, 2, 101, 1, 0)

    local output = paw.get_completion_items(101, 1, 0, 1, {
      keyword = '',
      insert_cost = 1,
      delete_cost = 1,
      substitude_cost = 2,
      max_cost = 2.0,
    })

    assert.are.equal(3, #output)
    assert.are.equal('snip', output[1].label)
    assert.are.equal(1, output[1].clientId)
    assert.are.equal('beta', output[2].label)
    assert.are.equal('alpha', output[3].label)
    assert.are.equal(2, output[3].clientId)
  end)
end)
