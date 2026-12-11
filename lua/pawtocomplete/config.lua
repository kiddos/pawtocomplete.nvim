local M = {}

local config = {
  completion = {
    abbr_max_len = 60,
    menu_max_len = 20,
    delay = 200,
    max_cost = 0.9,
    dist_difference = 0,
    insert_cost = 1,
    delete_cost = 1,
    substitude_cost = 2,
    trigger_keymap = '<C-Space>',
    keymap = {
      up = '<C-p>',
      down = '<C-n>',
      select = '<CR>',
      close = '<C-e>',
    },
    window = {
      symbol_width = 3,
      label_width = 38,
      detail_width = 20,
      max_height = 10,
      preview_min_width = 20,
      relative = 'cursor',
      style = 'minimal',
      border = 'rounded',
      zindex = 1001,
      row = 1,
      col = 0,
    },
    item_defaults = {
      kind = 1,
      label = '',
      detail = '',
    },
  },
  signature = {
    max_width = 120,
    min_width = 80,
    max_height = 6,
    delay = 100,
  },
}

M.merge_option = function(opt)
  opt = opt or {}
  local merged = vim.tbl_deep_extend('force', config, opt)
  for k, v in pairs(merged) do
    config[k] = v
  end
end

M.get_config = function()
  return config
end

return M
