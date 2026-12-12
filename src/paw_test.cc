#include <algorithm>
#include <cassert>
#include <cmath>
#include <iostream>
#include <string>
#include <vector>

#include "paw.h"

namespace {

void test_trim_and_whitespace() {
  assert(trim("  hello world \t\n") == "hello world");
  assert(trim("   \t\r\n") == "");
  assert(trim("abc") == "abc");

  assert(trim_long_text("hello", 10) == "hello");
  assert(trim_long_text("hello world", 5) == "hello...");

  assert(!has_none_space(""));
  assert(!has_none_space("   \t\n"));
  assert(has_none_space("  a "));

  assert(is_word_char('a'));
  assert(is_word_char('Z'));
  assert(is_word_char('0'));
  assert(is_word_char('_'));
  assert(is_word_char('-'));
  assert(!is_word_char('.'));
  assert(!is_word_char(' '));
  assert(!is_word_char(static_cast<char>(0xC3)));
}

void test_handled_completion_fields() {
  assert(is_handled_completion_field("label"));
  assert(is_handled_completion_field("textEdit"));
  assert(is_handled_completion_field("clientId"));
  assert(is_handled_completion_field("cost"));
  assert(!is_handled_completion_field("data"));
  assert(!is_handled_completion_field("documentation"));
  assert(!is_handled_completion_field("additionalTextEdits"));
}

void test_edit_distance_and_cost() {
  EditDistanceOption opt{
      .keyword = "abef",
      .insert_cost = 1,
      .delete_cost = 1,
      .substitude_cost = 2,
      .alpha = 2,
      .max_cost = 0.9,
      .beta = 2.0,
      .gamma = 0.1,
  };

  auto [d1, sub1] = edit_distance("xabefc", opt);
  auto [d2, sub2] = edit_distance("xabcef", opt);
  assert(sub1);
  assert(sub2);
  assert(d1 < d2);

  auto [d3, sub3] = edit_distance("zzz", opt);
  assert(!sub3);
  assert(d3 > 0.0);

  opt.keyword = "";
  auto [d_empty, sub_empty] = edit_distance("anything", opt);
  assert(sub_empty);
  assert(d_empty >= 0.0);

  assert(longest_common_prefix("FooBar", "foox") == 3);
  assert(longest_common_prefix("abc", "xyz") == 0);

  opt.keyword = "foo";
  double c_prefix = compute_cost("FooX", 1.0, opt);
  double c_non_prefix = compute_cost("xFoo", 1.0, opt);
  assert(c_prefix < c_non_prefix);
}

void test_get_text_set_text_edit_and_compare() {
  CompletionItem item_filter;
  item_filter.label = "lbl";
  item_filter.insert_text = "ins";
  item_filter.filter_text = "flt";
  assert(get_text(item_filter) == "flt");

  CompletionItem item_insert;
  item_insert.label = "lbl";
  item_insert.insert_text = "ins";
  assert(get_text(item_insert) == "ins");

  CompletionItem item_label;
  item_label.label = "lbl";
  assert(get_text(item_label) == "lbl");

  std::vector<CompletionItem> items = {item_label};
  CompletionParam param{.line = 4, .start = 2, .cursor = 5};
  set_text_edit(items, param);
  assert(items[0].text_edit.has_value());
  assert(items[0].text_edit->new_text == "lbl");
  assert(items[0].text_edit->range.has_value());
  assert(items[0].text_edit->range->start.line == 4);
  assert(items[0].text_edit->range->start.character == 2);
  assert(items[0].text_edit->range->end.character == 5);

  CompletionItem snip;
  snip.label = "zzz";
  snip.insert_text_format = 2;
  snip.cost = 5.0;

  CompletionItem a_plain;
  a_plain.label = "alpha";
  a_plain.cost = 1.0;

  CompletionItem b_sorted;
  b_sorted.label = "beta";
  b_sorted.sort_text = "01";
  b_sorted.cost = 1.0;

  std::vector<CompletionItem> to_sort = {a_plain, b_sorted, snip};
  std::sort(to_sort.begin(), to_sort.end(), CompareCompletionItem());
  assert(to_sort[0].label == "zzz");
  assert(to_sort[1].label == "beta");
  assert(to_sort[2].label == "alpha");
}

void test_cat_state_transitions() {
  Cat cat;
  assert(cat.get_emoji() == u8"🐱");

  // 3 interactions -> SMILE
  for (int i = 0; i < 3; ++i) cat.Interact();
  assert(cat.get_emoji() == u8"😺");

  // 5 more -> HAPPY
  for (int i = 0; i < 5; ++i) cat.Interact();
  assert(cat.get_emoji() == u8"😸");

  // 10 more -> KISSING
  for (int i = 0; i < 10; ++i) cat.Interact();
  assert(cat.get_emoji() == u8"😽");

  // 2 more -> back to NORMAL
  for (int i = 0; i < 2; ++i) cat.Interact();
  assert(cat.get_emoji() == u8"🐱");
}

void test_utf8_and_formatting() {
  std::string icon = u8"󰉿";  // 4-byte UTF-8, 1 codepoint
  assert(utf8_codepoint_count(icon) == 1);
  assert(utf8_codepoint_count(u8"héllo") == 5);
  assert(utf8_prefix(u8"héllo", 2) == u8"hé");

  assert(pad_left_utf8(icon, 3) == std::string("  ") + icon);
  assert(pad_right_utf8(u8"hé", 4) == std::string(u8"hé") + "  ");

  assert(abbreviate(u8"  héllo_wörld  ", 7) == std::string(u8"héll") + "...");
  assert(abbreviate(u8"abc", 2) == "ab");

  std::string formatted =
      format_completion_item(icon, u8"héllo", "fn()", 3, 10, 6);
  // 1 leading space + 3 symbol + 2 spaces + 10 label + 1 space + 6 detail = 23 codepoints
  assert(utf8_codepoint_count(formatted) == 23);
}

}  // namespace

int main() {
  test_trim_and_whitespace();
  test_handled_completion_fields();
  test_edit_distance_and_cost();
  test_get_text_set_text_edit_and_compare();
  test_cat_state_transitions();
  test_utf8_and_formatting();
  std::cout << "ALL_PAW_CORE_TESTS_PASSED\n";
  return 0;
}
