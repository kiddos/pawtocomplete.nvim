#ifndef PAW_H
#define PAW_H

#include <chrono>
#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <utility>
#include <variant>
#include <vector>

#include <absl/container/flat_hash_map.h>

#include "lfu.h"

enum CompletionItemKind {
  Text = 1,
  Method = 2,
  Function = 3,
  Constructor = 4,
  Field = 5,
  Variable = 6,
  Class = 7,
  Interface = 8,
  Module = 9,
  Property = 10,
  Unit = 11,
  Value = 12,
  Enum = 13,
  Keyword = 14,
  Snippet = 15,
  Color = 16,
  File = 17,
  Reference = 18,
  Folder = 19,
  EnumMember = 20,
  Constant = 21,
  Struct = 22,
  Event = 23,
  Operator = 24,
  TypeParameter = 25,
};

enum CompletionTriggerKind {
  Invoked = 1,
  TriggerCharacter = 2,
  TriggerForIncompleteCompletions = 3,
};

struct Position {
  int line;
  int character;
};

struct Range {
  Position start;
  Position end;
};

struct TextEdit {
  std::string new_text;
  std::optional<Range> range;
  std::optional<Range> insert;
  std::optional<Range> replace;
};

struct LuaTable;

struct LuaNull {};

using LuaVariant = std::variant<LuaNull, bool, double, std::string,
                                std::shared_ptr<LuaTable>>;

struct LuaTable {
  std::vector<std::pair<LuaVariant, LuaVariant>> entries;
};

struct CompletionItem {
  std::string label;
  std::optional<CompletionItemKind> kind;
  std::optional<std::string> detail;
  std::optional<std::string> sort_text;
  std::optional<std::string> filter_text;
  std::optional<std::string> insert_text;
  std::optional<int> insert_text_format;
  std::optional<TextEdit> text_edit;
  std::vector<std::pair<std::string, LuaVariant>> extra_fields;
  int client_id;
  double cost;
  bool is_subseq;
};

struct EditDistanceOption {
  std::string keyword;
  int insert_cost;
  int delete_cost;
  int substitude_cost;
  int alpha;
  double max_cost;
  double beta;
  double gamma;
};

struct CompletionParam {
  int line;
  int start;
  int cursor;
};

enum CatState {
  NORMAL,
  SMILE,
  HAPPY,
  KISSING,
  WRY,
  POUTING,
  CRYING,
};

class Cat {
 public:
  Cat();
  void Interact();
  std::string get_emoji() const;

 private:
  CatState state_;
  int counter_;
  std::chrono::time_point<std::chrono::system_clock> last_interact_;
};

struct CacheKey {
  int bufnr;
  int line;
  int col;

  bool operator==(const CacheKey& key) const {
    return bufnr == key.bufnr && line == key.line && col == key.col;
  }

  template <typename H>
  friend H AbslHashValue(H h, const CacheKey& key) {
    return H::combine(std::move(h), key.bufnr, key.line, key.col);
  }
};

struct HashCacheKey {
  size_t operator()(const CacheKey& key) const {
    return std::hash<int>()(key.bufnr) ^ std::hash<int>()(key.line) ^ std::hash<int>()(key.col);
  }
};

constexpr int DEFAULT_CACHE_SIZE = 32768;

struct Context {
  std::mutex mutex;
  LFU<CacheKey, std::vector<CompletionItem>, HashCacheKey, DEFAULT_CACHE_SIZE> completion_items;
  // absl::flat_hash_map<CacheKey, std::vector<CompletionItem>, HashCacheKey> completion_items;
  Cat cat;
};

constexpr int MAX_STARS = 5;

std::string trim(const std::string& str);
std::string trim_long_text(const std::string& s, size_t max_len);
bool has_none_space(const char* s);
bool is_word_char(char c);
bool is_handled_completion_field(std::string_view key);
std::pair<double, bool> edit_distance(const std::string& s1,
                                      const EditDistanceOption& option);

struct CompareCompletionItem {
  bool operator()(const CompletionItem& a, const CompletionItem& b) const;
};

std::string& get_text(CompletionItem& item);
void set_text_edit(std::vector<CompletionItem>& items, CompletionParam& param);
int longest_common_prefix(const std::string& s1, const std::string& s2);
double compute_cost(const std::string& text, double dist,
                    const EditDistanceOption& option);

size_t utf8_codepoint_count(const std::string& s);
std::string utf8_prefix(const std::string& s, size_t max_codepoints);
std::string pad_right_utf8(const std::string& s, size_t target_width);
std::string pad_left_utf8(const std::string& s, size_t target_width);
std::string abbreviate(const std::string& str, size_t length);
std::string format_completion_item(const std::string& symbol,
                                   const std::string& label,
                                   const std::string& detail,
                                   size_t symbol_width, size_t label_width,
                                   size_t detail_width);

#endif /* end of include guard: PAW_H */
