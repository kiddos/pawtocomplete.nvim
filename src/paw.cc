extern "C" {
#include <string.h>

#include "lauxlib.h"
#include "lua.h"
}

#include <absl/strings/str_format.h>

#include <algorithm>
#include <cctype>
#include <cmath>
#include <limits>
#include <string_view>
#include <vector>

#include "paw.h"

/**
 * param1: input (string) text to trim and truncate
 * param2: max_len (integer) maximum length before appending "..."
 * returns: trimmed string
 */
int lua_trim_long_text(lua_State* L) {
  const char* input = luaL_checkstring(L, 1);
  int max_len = luaL_checkint(L, 2);
  std::string t = trim(input);
  std::string trimmed = trim_long_text(t, max_len);
  lua_pushstring(L, trimmed.c_str());
  return 1;
}

/**
 * param1: input (table|string) array of strings or single string
 * returns: boolean indicating whether input contains only whitespace
 */
int lua_is_whitespace(lua_State* L) {
  if (lua_istable(L, 1)) {
    lua_pushnil(L);

    bool is_whitespace = true;
    while (lua_next(L, 1) != 0) {
      // Key is at index -2, value at -1
      if (!lua_isnumber(L, -2)) {
        lua_pop(L, 1);
        is_whitespace = false;
        break;
      }

      if (lua_isstring(L, -1)) {
        const char* value = lua_tostring(L, -1);
        if (has_none_space(value)) {
          lua_pop(L, 1);
          is_whitespace = false;
          break;
        }
      } else {
        lua_pop(L, 1);
        is_whitespace = false;
        break;
      }
      lua_pop(L, 1);
    }
    lua_pushboolean(L, is_whitespace);
  } else if (lua_isstring(L, 1)) {
    const char* input = luaL_checkstring(L, 1);
    size_t len = strlen(input);
    bool is_whitespace = true;
    for (size_t i = 0; i < len; ++i) {
      if (!std::isspace(static_cast<unsigned char>(input[i]))) {
        is_whitespace = false;
      }
    }
    lua_pushboolean(L, is_whitespace);
  }
  return 1;
}

/**
 * param1: input (string) line text up to cursor
 * returns: 0-indexed start offset of the trailing word, or nil if none
 */
int lua_find_last_word_index(lua_State* L) {
  const char* input = luaL_checkstring(L, 1);
  size_t len = strlen(input);
  int last_word_index = -1;
  for (int i = len - 1; i >= 0; --i) {
    if (is_word_char(input[i])) {
      last_word_index = i;
    } else {
      break;
    }
  }
  if (last_word_index >= 0) {
    lua_pushnumber(L, last_word_index);
  } else {
    lua_pushnil(L);
  }
  return 1;
}

/**
 * param1: input (string) line text up to cursor
 * param2: trigger_str (string) trigger character (uses first byte)
 * returns: 0-indexed offset of matching trigger character, or nil if none
 */
int lua_find_last_trigger_index(lua_State* L) {
  const char* input = luaL_checkstring(L, 1);
  const char* trigger_str = luaL_checkstring(L, 2);
  char trigger_char = trigger_str[0];
  size_t len = strlen(input);
  int index = -1;
  for (int i = len - 1; i >= 0; --i) {
    if (!is_word_char(input[i])) {
      if (input[i] == trigger_char) {
        index = i;
      }
      break;
    }
  }

  if (index >= 0) {
    lua_pushnumber(L, index);
  } else {
    lua_pushnil(L);
  }
  return 1;
}

/**
 * param1: table (table) root table to traverse
 * param2: keys (table) 1-indexed array of keys: table[keys[1]][keys[2]][...]
 * returns: nested value or nil if any intermediate key is missing/non-table
 */
int lua_table_get(lua_State* L) {
  if (!lua_istable(L, 1) || !lua_istable(L, 2)) {
    lua_pushnil(L);
    return 1;
  }

  int list_len = static_cast<int>(lua_objlen(L, 2));

  lua_pushvalue(L, 1);

  for (int i = 1; i <= list_len; ++i) {
    if (!lua_istable(L, -1)) {
      lua_pop(L, 1);
      lua_pushnil(L);
      return 1;
    }

    lua_pushinteger(L, i);
    lua_gettable(L, 2);

    lua_pushvalue(L, -2);
    lua_pushvalue(L, -2);

    lua_gettable(L, -2);

    if (lua_isnil(L, -1)) {
      lua_pushnil(L);
      return 1;
    }

    lua_replace(L, -3);
    lua_pop(L, 1);
  }

  lua_replace(L, 1);
  lua_settop(L, 1);
  return 1;
}

/**
 * param1: client (table) LSP client table with server_capabilities
 * param2: line_to_cursor (string) current line text before cursor
 * returns: 0-indexed completion start column, or -1 if no trigger matched
 */
int lua_get_completion_start(lua_State* L) {
  luaL_checktype(L, 1, LUA_TTABLE);
  luaL_checkstring(L, 2);

  int start = -1;

  lua_newtable(L);
  lua_pushstring(L, "server_capabilities");
  lua_rawseti(L, -2, 1);
  lua_pushstring(L, "completionProvider");
  lua_rawseti(L, -2, 2);
  lua_pushstring(L, "triggerCharacters");
  lua_rawseti(L, -2, 3);

  // Call lua_table_get(client, keys)
  lua_pushcfunction(L, lua_table_get);
  lua_pushvalue(L, 1);
  lua_pushvalue(L, 3);
  lua_call(L, 2, 1);

  if (lua_isnil(L, -1)) {
    lua_pop(L, 2);
    lua_pushnumber(L, start);
    return 1;
  }

  luaL_checktype(L, -1, LUA_TTABLE);
  int triggers_idx = lua_gettop(L);

  lua_pushnil(L);  // first key for lua_next
  while (lua_next(L, triggers_idx) != 0) {
    const char* trigger_char = lua_tostring(L, -1);

    if (trigger_char) {
      lua_pushcfunction(L, lua_find_last_trigger_index);
      lua_pushvalue(L, 2);   // line_to_cursor
      lua_pushvalue(L, -3);  // trigger_char (value)
      lua_call(L, 2, 1);     // stack: ..., triggers, key, value, result

      if (!lua_isnil(L, -1)) {
        int result = (int)lua_tonumber(L, -1);
        // completion should trigger at trigger character + 1
        int candidate = result + 1;
        if (candidate > start) start = candidate;
      }
      lua_pop(L, 1);
    }

    lua_pop(L, 1);
  }

  lua_pushnumber(L, start);
  return 1;
}

CompletionItemKind get_completion_item_kind(lua_State* L, const char* key) {
  lua_getfield(L, -1, key);
  CompletionItemKind kind =
      static_cast<CompletionItemKind>(luaL_optinteger(L, -1, 1));
  lua_pop(L, 1);
  return kind;
}

std::optional<int> get_optional_int(lua_State* L, const char* key) {
  lua_getfield(L, -1, key);
  if (lua_isnil(L, -1)) {
    lua_pop(L, 1);
    return std::nullopt;
  }
  auto val = luaL_optinteger(L, -1, 1);
  lua_pop(L, 1);
  return std::optional<int>(val);
}

std::optional<std::string> get_optional_string(lua_State* L, const char* key) {
  lua_getfield(L, -1, key);
  std::optional<std::string> result;
  if (lua_isstring(L, -1)) {
    result = std::optional<std::string>(lua_tostring(L, -1));
  }
  lua_pop(L, 1);
  return result;
}

std::optional<Range> get_optional_range(lua_State* L, const char* key) {
  lua_getfield(L, -1, key);
  std::optional<Range> range;
  if (lua_istable(L, -1)) {
    range.emplace(Range{});

    lua_getfield(L, -1, "start");
    if (lua_istable(L, -1)) {
      lua_getfield(L, -1, "line");
      range->start.line = luaL_checkinteger(L, -1);
      lua_pop(L, 1);
      lua_getfield(L, -1, "character");
      range->start.character = luaL_checkinteger(L, -1);
      lua_pop(L, 1);
    }
    lua_pop(L, 1);
    lua_getfield(L, -1, "end");
    if (lua_istable(L, -1)) {
      lua_getfield(L, -1, "line");
      range->end.line = luaL_checkinteger(L, -1);
      lua_pop(L, 1);
      lua_getfield(L, -1, "character");
      range->end.character = luaL_checkinteger(L, -1);
      lua_pop(L, 1);
    }
    lua_pop(L, 1);
  }
  lua_pop(L, 1);
  return range;
}

std::optional<TextEdit> get_optional_text_edit(lua_State* L, const char* key) {
  lua_getfield(L, -1, key);
  std::optional<TextEdit> edit;
  if (lua_istable(L, -1)) {
    auto new_text = get_optional_string(L, "newText");
    edit.emplace(TextEdit{
        .new_text = new_text ? *new_text : "",
        .range = get_optional_range(L, "range"),
        .insert = get_optional_range(L, "insert"),
        .replace = get_optional_range(L, "replace"),
    });
  }
  lua_pop(L, 1);
  return edit;
}

constexpr int kMaxLuaValueDepth = 64;

bool is_vim_nil(lua_State* L, int idx) {
  int abs_idx = (idx < 0) ? (lua_gettop(L) + idx + 1) : idx;
  lua_getglobal(L, "vim");
  if (!lua_istable(L, -1)) {
    lua_pop(L, 1);
    return false;
  }
  lua_getfield(L, -1, "NIL");
  bool eq = !lua_isnil(L, -1) && lua_rawequal(L, abs_idx, -1) != 0;
  lua_pop(L, 2);
  return eq;
}

void push_vim_nil(lua_State* L) {
  lua_getglobal(L, "vim");
  if (lua_istable(L, -1)) {
    lua_getfield(L, -1, "NIL");
    if (!lua_isnil(L, -1)) {
      lua_remove(L, -2);
      return;
    }
    lua_pop(L, 1);
  }
  lua_pop(L, 1);
  lua_pushnil(L);
}

std::optional<LuaVariant> parse_lua_value(lua_State* L, int idx, int depth) {
  if (depth > kMaxLuaValueDepth) {
    return std::nullopt;
  }
  int abs_idx = (idx < 0) ? (lua_gettop(L) + idx + 1) : idx;
  switch (lua_type(L, abs_idx)) {
    case LUA_TBOOLEAN:
      return LuaVariant(lua_toboolean(L, abs_idx) != 0);
    case LUA_TNUMBER:
      return LuaVariant(static_cast<double>(lua_tonumber(L, abs_idx)));
    case LUA_TSTRING: {
      size_t len = 0;
      const char* s = lua_tolstring(L, abs_idx, &len);
      return LuaVariant(std::string(s, len));
    }
    case LUA_TUSERDATA:
    case LUA_TLIGHTUSERDATA:
      if (is_vim_nil(L, abs_idx)) {
        return LuaVariant(LuaNull{});
      }
      return std::nullopt;
    case LUA_TTABLE: {
      if (!lua_checkstack(L, 4)) {
        return std::nullopt;
      }
      auto table = std::make_shared<LuaTable>();
      lua_pushnil(L);
      while (lua_next(L, abs_idx) != 0) {
        auto key = parse_lua_value(L, -2, depth + 1);
        auto val = parse_lua_value(L, -1, depth + 1);
        if (key && val) {
          table->entries.emplace_back(std::move(*key), std::move(*val));
        }
        lua_pop(L, 1);
      }
      return LuaVariant(std::move(table));
    }
    default:
      return std::nullopt;
  }
}

void push_lua_value(lua_State* L, const LuaVariant& var) {
  std::visit(
      [L](const auto& v) {
        using T = std::decay_t<decltype(v)>;
        if constexpr (std::is_same_v<T, LuaNull>) {
          push_vim_nil(L);
        } else if constexpr (std::is_same_v<T, bool>) {
          lua_pushboolean(L, v ? 1 : 0);
        } else if constexpr (std::is_same_v<T, double>) {
          lua_pushnumber(L, v);
        } else if constexpr (std::is_same_v<T, std::string>) {
          lua_pushlstring(L, v.data(), v.size());
        } else if constexpr (std::is_same_v<T, std::shared_ptr<LuaTable>>) {
          lua_checkstack(L, 4);
          lua_newtable(L);
          if (v) {
            for (const auto& [k, elem] : v->entries) {
              push_lua_value(L, k);
              push_lua_value(L, elem);
              lua_settable(L, -3);
            }
          }
        }
      },
      var);
}

CompletionItem parse_completion_item(lua_State* L) {
  CompletionItem item;
  auto label = get_optional_string(L, "label");
  item.label = label ? trim(*label) : "";
  item.kind = get_completion_item_kind(L, "kind");
  item.detail = get_optional_string(L, "detail");
  item.sort_text = get_optional_string(L, "sortText");
  item.filter_text = get_optional_string(L, "filterText");
  item.insert_text = get_optional_string(L, "insertText");
  item.insert_text_format = get_optional_int(L, "insertTextFormat");
  item.text_edit = get_optional_text_edit(L, "textEdit");

  int table_idx = lua_gettop(L);
  lua_pushnil(L);
  while (lua_next(L, table_idx) != 0) {
    if (lua_type(L, -2) == LUA_TSTRING) {
      size_t key_len = 0;
      const char* key_ptr = lua_tolstring(L, -2, &key_len);
      std::string_view key(key_ptr, key_len);
      if (!is_handled_completion_field(key)) {
        auto val = parse_lua_value(L, -1, 0);
        if (val) {
          item.extra_fields.emplace_back(std::string(key), std::move(*val));
        }
      }
    }
    lua_pop(L, 1);
  }
  return item;
}

std::vector<CompletionItem> parse_completion_items(lua_State* L) {
  std::vector<CompletionItem> items;

  lua_pushnil(L);
  while (lua_next(L, -2) != 0) {
    if (lua_istable(L, -1)) {
      items.push_back(parse_completion_item(L));
    }
    lua_pop(L, 1);
  }
  return items;
}

void push_position(lua_State* L, const Position& p) {
  lua_newtable(L);
  lua_pushinteger(L, p.line);
  lua_setfield(L, -2, "line");
  lua_pushinteger(L, p.character);
  lua_setfield(L, -2, "character");
}

void push_range(lua_State* L, const Range& r) {
  lua_newtable(L);
  push_position(L, r.start);
  lua_setfield(L, -2, "start");
  push_position(L, r.end);
  lua_setfield(L, -2, "end");
}

void push_text_edit(lua_State* L, const TextEdit& edit) {
  lua_newtable(L);
  lua_pushstring(L, edit.new_text.c_str());
  lua_setfield(L, -2, "newText");

  if (edit.range) {
    push_range(L, *edit.range);
    lua_setfield(L, -2, "range");
  }

  if (edit.insert) {
    push_range(L, *edit.insert);
    lua_setfield(L, -2, "insert");
  }

  if (edit.replace) {
    push_range(L, *edit.replace);
    lua_setfield(L, -2, "replace");
  }
}

void push_completion_item(lua_State* L, const CompletionItem& item) {
  lua_newtable(L);
  for (const auto& [key, val] : item.extra_fields) {
    lua_pushlstring(L, key.data(), key.size());
    push_lua_value(L, val);
    lua_settable(L, -3);
  }
  lua_pushstring(L, item.label.c_str());
  lua_setfield(L, -2, "label");
  if (item.kind) {
    lua_pushinteger(L, *item.kind);
    lua_setfield(L, -2, "kind");
  }
  if (item.detail) {
    lua_pushstring(L, item.detail->c_str());
    lua_setfield(L, -2, "detail");
  }
  if (item.sort_text) {
    lua_pushstring(L, item.sort_text->c_str());
    lua_setfield(L, -2, "sortText");
  }
  if (item.filter_text) {
    lua_pushstring(L, item.filter_text->c_str());
    lua_setfield(L, -2, "filterText");
  }
  if (item.insert_text) {
    lua_pushstring(L, item.insert_text->c_str());
    lua_setfield(L, -2, "insertText");
  }
  if (item.insert_text_format) {
    lua_pushinteger(L, *item.insert_text_format);
    lua_setfield(L, -2, "insertTextFormat");
  }
  if (item.text_edit) {
    push_text_edit(L, *item.text_edit);
    lua_setfield(L, -2, "textEdit");
  }
  lua_pushnumber(L, item.client_id);
  lua_setfield(L, -2, "clientId");

  lua_pushnumber(L, item.cost);
  lua_setfield(L, -2, "cost");
}

void push_completion_items(lua_State* L,
                           const std::vector<CompletionItem>& items) {
  lua_newtable(L);
  int index = 1;
  for (const auto& item : items) {
    push_completion_item(L, item);
    lua_rawseti(L, -2, index++);
  }
}

EditDistanceOption parse_edit_distance_option(lua_State* L) {
  EditDistanceOption option;
  auto keyword = get_optional_string(L, "keyword");
  option.keyword = keyword ? *keyword : "";

  lua_getfield(L, -1, "insert_cost");
  option.insert_cost = luaL_optinteger(L, -1, 0);
  lua_pop(L, 1);

  lua_getfield(L, -1, "delete_cost");
  option.delete_cost = luaL_optinteger(L, -1, 0);
  lua_pop(L, 1);

  lua_getfield(L, -1, "substitude_cost");
  option.substitude_cost = luaL_optinteger(L, -1, 0);
  lua_pop(L, 1);

  lua_getfield(L, -1, "max_cost");
  option.max_cost = luaL_optnumber(L, -1, 1.0);
  lua_pop(L, 1);

  // largest alpha bias toward prefix
  lua_getfield(L, -1, "alpha");
  option.alpha = luaL_optinteger(L, -1, 2);
  lua_pop(L, 1);

  // prefer longer prefix matched
  lua_getfield(L, -1, "beta");
  option.beta = luaL_optnumber(L, -1, 2.0);
  lua_pop(L, 1);

  // penalize for long completion
  lua_getfield(L, -1, "gamma");
  option.gamma = luaL_optnumber(L, -1, 0.1);
  lua_pop(L, 1);

  return option;
}

CompletionParam parse_completion_param(lua_State* L) {
  CompletionParam param;

  lua_getfield(L, -1, "line");
  param.line = luaL_optinteger(L, -1, 0);
  lua_pop(L, 1);

  lua_getfield(L, -1, "start");
  param.start = luaL_optinteger(L, -1, 0);
  lua_pop(L, 1);

  lua_getfield(L, -1, "cursor");
  param.cursor = luaL_optinteger(L, -1, 0);
  lua_pop(L, 1);

  return param;
}

/**
 * param1: trigger_chars (table) array of trigger character strings
 * param2: line (string) current line text
 * param3: start (integer) 0-indexed offset in line to inspect
 * returns: { triggerCharacter, triggerKind } table or nil
 */
int lua_find_trigger_context(lua_State* L) {
  if (lua_istable(L, 1)) {
    std::string line = luaL_checkstring(L, 2);
    int start = luaL_checkint(L, 3);
    const char c =
        (start >= 0 && static_cast<size_t>(start) < line.size()) ? line[start]
                                                                 : '\0';
    if (c == '\0') {
      lua_pushnil(L);
      return 1;
    }

    lua_pushnil(L);

    std::string trigger_char;
    while (lua_next(L, 1) != 0) {
      // Key is at index -2, value at -1
      if (lua_isstring(L, -1)) {
        const char* value = lua_tostring(L, -1);
        if (value && c == value[0]) {
          if (trigger_char.empty()) {
            trigger_char.push_back(c);
          }
        }
      }
      lua_pop(L, 1);
    }

    if (!trigger_char.empty()) {
      lua_newtable(L);
      lua_pushstring(L, trigger_char.c_str());
      lua_setfield(L, -2, "triggerCharacter");
      lua_pushinteger(L, TriggerCharacter);
      lua_setfield(L, -2, "triggerKind");
    } else {
      lua_pushnil(L);
    }
  } else {
    lua_pushnil(L);
  }
  return 1;
}

static Context context;

/**
 * params: none
 * clears all cached completion items
 */
int lua_clear_items(lua_State*) {
  context.completion_items.clear();
  return 0;
}

/**
 * param1: list of items
 * param2: client_id
 * param3: bufnr
 * param4: line (1-indexed)
 * param5: col (1-indexed)
 */
int lua_insert_items(lua_State* L) {
  std::lock_guard<std::mutex> lock(context.mutex);

  luaL_checktype(L, 1, LUA_TTABLE);
  lua_pushvalue(L, 1);
  std::vector<CompletionItem> items = parse_completion_items(L);
  lua_pop(L, 1);

  int client_id = luaL_checkint(L, 2);
  int bufnr = luaL_checkint(L, 3);
  int line = luaL_checkint(L, 4);
  int col = luaL_checkint(L, 5);
  CacheKey key{bufnr, line, col};

  std::vector<CompletionItem>& completion_items =
      context.completion_items.get(key);
  for (auto& item : items) {
    item.client_id = client_id;
    completion_items.push_back(std::move(item));
  }
  return 0;
}

/**
 * params: none
 * advances the cat mood state machine based on interaction timing
 */
int lua_interact(lua_State*) {
  std::lock_guard<std::mutex> lock(context.mutex);
  context.cat.Interact();
  return 0;
}

/**
 * params: none
 * returns: current cat mood emoji string
 */
int lua_cat_emoji(lua_State* L) {
  std::lock_guard<std::mutex> lock(context.mutex);
  std::string emoji = context.cat.get_emoji();
  lua_pushstring(L, emoji.c_str());
  return 1;
}

/**
 * param1: bufnr
 * param2: line (1-indexed)
 * param3: col (1-indexed)
 * param4: start (1-indexed)
 * param5: edit distance option
 * param6: optional end_col (defaults to col)
 */
int lua_get_completion_items(lua_State* L) {
  std::lock_guard<std::mutex> lock(context.mutex);

  int bufnr = luaL_checkinteger(L, 1);
  int line = luaL_checkinteger(L, 2);
  int col = luaL_checkinteger(L, 3);
  int start = luaL_checkinteger(L, 4);
  luaL_checktype(L, 5, LUA_TTABLE);
  int end_col = luaL_optinteger(L, 6, col);

  CacheKey key{bufnr, line, col};

  if (!context.completion_items.has_value(key)) {
    lua_newtable(L);
    return 1;
  }

  lua_pushvalue(L, 5);
  EditDistanceOption option = parse_edit_distance_option(L);
  lua_pop(L, 1);

  std::vector<CompletionItem>& items = context.completion_items.get(key);

  for (auto& item : items) {
    std::string& text = get_text(item);
    auto [dist, is_subseq] = edit_distance(text, option);
    item.cost = compute_cost(text, dist, option);
    item.is_subseq = is_subseq;
  }

  if (!items.empty()) {
    double max_cost = items[0].cost;
    double min_cost = items[0].cost;
    for (size_t i = 1; i < items.size(); ++i) {
      max_cost = fmax(max_cost, items[i].cost);
      min_cost = fmin(min_cost, items[i].cost);
    }
    double range = max_cost - min_cost;
    for (size_t i = 0; i < items.size(); ++i) {
      items[i].cost = (items[i].cost - min_cost) / (range + 1e-6) * MAX_STARS;
    }
  }

  const double cost_threshold = option.max_cost * MAX_STARS;
  const bool apply_max_cost = items.size() > 1;
  std::vector<CompletionItem> output;
  for (auto& item : items) {
    if (item.is_subseq && (!apply_max_cost || item.cost <= cost_threshold)) {
      output.push_back(item);
    }
  }

  for (auto& item : output) {
    if (!item.text_edit.has_value()) {
      TextEdit te;
      te.new_text = get_text(item);
      Position s = {line - 1, start - 1};
      Position e = {line - 1, end_col};
      te.range = Range{s, e};
      item.text_edit = std::optional(te);
    } else {
      if (item.text_edit->range) {
        item.text_edit->range->end.character = end_col;
      }
      if (item.text_edit->insert) {
        item.text_edit->insert->end.character = end_col;
      }
      if (item.text_edit->replace) {
        item.text_edit->replace->end.character = end_col;
      }
    }
  }

  std::sort(output.begin(), output.end(), CompareCompletionItem());

  push_completion_items(L, output);
  return 1;
}

/**
 * param1: bufnr
 * param2: line (1-indexed)
 * param3: col (1-indexed)
 */
int lua_has_cache(lua_State* L) {
  std::lock_guard<std::mutex> lock(context.mutex);

  int bufnr = luaL_checkinteger(L, 1);
  int line = luaL_checkinteger(L, 2);
  int col = luaL_checkinteger(L, 3);

  CacheKey key{bufnr, line, col};

  bool has_value = context.completion_items.has_value(key);
  lua_pushboolean(L, has_value);
  return 1;
}

/**
 * params: none
 * clears all cached completion items
 */
int lua_clear_completion_items(lua_State*) {
  std::lock_guard<std::mutex> lock(context.mutex);
  context.completion_items.clear();
  return 0;
}

/**
 * param1: cost (number) normalized completion cost in [0, 5]
 * returns: star rating string (0 to 5 stars)
 */
int lua_get_stars(lua_State* L) {
  double cost = luaL_checknumber(L, 1);
  double p = static_cast<double>(MAX_STARS) - cost;
  int num_stars = std::clamp(static_cast<int>(std::round(p)), 0, MAX_STARS);
  std::string star = "⭐";
  std::string stars;
  for (int i = 0; i < num_stars; ++i) {
    stars += star;
  }

  lua_pushstring(L, stars.c_str());
  return 1;
}

/**
 * param1: item (table) { symbol, label, detail, symbol_width, label_width, detail_width }
 * returns: formatted menu line string
 */
int lua_format_completion_item(lua_State* L) {
  luaL_checktype(L, 1, LUA_TTABLE);
  lua_pushvalue(L, 1);

  std::string symbol = get_optional_string(L, "symbol").value_or("");
  std::string label = get_optional_string(L, "label").value_or("");
  std::string detail = get_optional_string(L, "detail").value_or("");

  lua_getfield(L, -1, "symbol_width");
  size_t symbol_width = static_cast<size_t>(std::max<lua_Integer>(0, luaL_optinteger(L, -1, 0)));
  lua_pop(L, 1);

  lua_getfield(L, -1, "label_width");
  size_t label_width = static_cast<size_t>(std::max<lua_Integer>(0, luaL_optinteger(L, -1, 0)));
  lua_pop(L, 1);

  lua_getfield(L, -1, "detail_width");
  size_t detail_width = static_cast<size_t>(std::max<lua_Integer>(0, luaL_optinteger(L, -1, 0)));
  lua_pop(L, 1);

  std::string output = format_completion_item(
      symbol, label, detail, symbol_width, label_width, detail_width);

  lua_pop(L, 1);

  lua_pushlstring(L, output.data(), output.size());
  return 1;
}

// paw module
extern "C" int luaopen_paw(lua_State* L) {
  lua_newtable(L);

  lua_pushcfunction(L, lua_trim_long_text);
  lua_setfield(L, -2, "trim_long_text");

  lua_pushcfunction(L, lua_is_whitespace);
  lua_setfield(L, -2, "is_whitespace");

  lua_pushcfunction(L, lua_find_last_word_index);
  lua_setfield(L, -2, "find_last_word_index");

  lua_pushcfunction(L, lua_find_last_trigger_index);
  lua_setfield(L, -2, "find_last_trigger_index");

  lua_pushcfunction(L, lua_get_completion_start);
  lua_setfield(L, -2, "get_completion_start");

  lua_pushcfunction(L, lua_table_get);
  lua_setfield(L, -2, "table_get");

  lua_pushcfunction(L, lua_find_trigger_context);
  lua_setfield(L, -2, "find_trigger_context");

  lua_pushcfunction(L, lua_interact);
  lua_setfield(L, -2, "interact");

  lua_pushcfunction(L, lua_cat_emoji);
  lua_setfield(L, -2, "cat_emoji");

  lua_pushcfunction(L, lua_insert_items);
  lua_setfield(L, -2, "insert_items");

  lua_pushcfunction(L, lua_get_completion_items);
  lua_setfield(L, -2, "get_completion_items");

  lua_pushcfunction(L, lua_has_cache);
  lua_setfield(L, -2, "has_cache");

  lua_pushcfunction(L, lua_clear_completion_items);
  lua_setfield(L, -2, "clear_completion_items");

  lua_pushcfunction(L, lua_get_stars);
  lua_setfield(L, -2, "get_stars");

  lua_pushcfunction(L, lua_format_completion_item);
  lua_setfield(L, -2, "format_completion_item");
  return 1;
}
