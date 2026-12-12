#include "paw.h"

#include <algorithm>
#include <cctype>
#include <cstring>
#include <limits>
#include <string_view>

std::string trim(const std::string& str) {
  size_t first = str.find_first_not_of(" \t\n\r");
  if (first == std::string::npos) {
    return "";
  }
  size_t last = str.find_last_not_of(" \t\n\r");
  return str.substr(first, (last - first + 1));
}

std::string trim_long_text(const std::string& s, size_t max_len) {
  if (s.length() > max_len) {
    return s.substr(0, max_len) + "...";
  }
  return s;
}

bool has_none_space(const char* s) {
  size_t len = std::strlen(s);
  if (len > 0) {
    for (size_t i = 0; i < len; ++i) {
      if (!std::isspace(static_cast<unsigned char>(s[i]))) {
        return true;
      }
    }
  }
  return false;
}

bool is_word_char(char c) {
  unsigned char uc = static_cast<unsigned char>(c);
  return std::isalnum(uc) || uc == '_' || uc == '-';
}

bool is_handled_completion_field(std::string_view key) {
  return key == "label" || key == "kind" || key == "detail" ||
         key == "sortText" || key == "filterText" || key == "insertText" ||
         key == "insertTextFormat" || key == "textEdit" ||
         key == "clientId" || key == "cost";
}

std::pair<double, bool> edit_distance(const std::string& s1,
                                      const EditDistanceOption& option) {
  const std::string& s2 = option.keyword;
  const int insert_cost = option.insert_cost;
  const int delete_cost = option.delete_cost;
  const int substitude_cost = option.substitude_cost;

  const size_t len1 = s1.length();
  const size_t len2 = s2.length();

  std::vector<double> dp(len2 + 1);
  std::vector<double> next_dp(len2 + 1);
  for (size_t j = 0; j <= len2; ++j) {
    dp[j] = static_cast<double>(j * insert_cost);
  }

  const double max_len = static_cast<double>(std::max(len1, len2));
  for (size_t i = 1; i <= len1; ++i) {
    next_dp[0] = static_cast<double>(i * delete_cost);
    for (size_t j = 1; j <= len2; ++j) {
      double weight = option.alpha *
                      (1.0 - static_cast<double>(std::min(i, j)) / max_len);
      if (std::tolower(static_cast<unsigned char>(s1[i - 1])) ==
          std::tolower(static_cast<unsigned char>(s2[j - 1]))) {
        next_dp[j] = dp[j - 1];
      } else {
        next_dp[j] =
            std::min({dp[j] + delete_cost + weight,            // Deletion
                      next_dp[j - 1] + insert_cost + weight,   // Insertion
                      dp[j - 1] + substitude_cost + weight});  // Substitution
      }
    }
    dp = next_dp;
  }
  bool is_subseq = false;
  if (len2 > 0) {
    for (size_t i = 0, j = 0; i < len1; ++i) {
      if (std::tolower(static_cast<unsigned char>(s1[i])) ==
          std::tolower(static_cast<unsigned char>(s2[j]))) {
        j++;
      }
      if (j == len2) {
        is_subseq = true;
        break;
      }
    }
  } else {
    is_subseq = true;
  }
  return {dp[len2], is_subseq};
}

bool CompareCompletionItem::operator()(const CompletionItem& a,
                                       const CompletionItem& b) const {
  int format_a = a.insert_text_format ? *a.insert_text_format : 1;
  int format_b = b.insert_text_format ? *b.insert_text_format : 1;
  if (format_a == format_b) {
    double cost_a = a.cost;
    double cost_b = b.cost;

    if (cost_a != cost_b) {
      return cost_a < cost_b;
    }

    const std::string& sort_a = a.sort_text ? *a.sort_text : a.label;
    const std::string& sort_b = b.sort_text ? *b.sort_text : b.label;
    if (sort_a != sort_b) {
      return sort_a < sort_b;
    }
    return a.label < b.label;
  }
  return format_a > format_b;
}

std::string& get_text(CompletionItem& item) {
  if (item.filter_text) {
    return *item.filter_text;
  }
  if (item.insert_text) {
    return *item.insert_text;
  }
  return item.label;
}

void set_text_edit(std::vector<CompletionItem>& items, CompletionParam& param) {
  for (auto& item : items) {
    if (!item.text_edit.has_value()) {
      TextEdit te;
      te.new_text = get_text(item);
      Position start = {param.line, param.start};
      Position end = {param.line, param.cursor};
      te.range = Range{start, end};
      item.text_edit = std::optional(te);
    } else {
      if (item.text_edit->range) {
        item.text_edit->range->end.character = param.cursor;
      }
      if (item.text_edit->insert) {
        item.text_edit->insert->end.character = param.cursor;
      }
      if (item.text_edit->replace) {
        item.text_edit->replace->end.character = param.cursor;
      }
    }
  }
}

int longest_common_prefix(const std::string& s1, const std::string& s2) {
  int n = std::min(s1.length(), s2.length());
  for (int i = 0; i < n; ++i) {
    if (std::tolower(static_cast<unsigned char>(s1[i])) !=
        std::tolower(static_cast<unsigned char>(s2[i]))) {
      return i;
    }
  }
  return n;
}

double compute_cost(const std::string& text, double dist,
                    const EditDistanceOption& option) {
  if (option.keyword.length() == 0 && text.length() == 0) {
    return std::numeric_limits<int>::max();
  }
  int C = std::max(
      {option.substitude_cost, option.insert_cost, option.delete_cost});
  double P = longest_common_prefix(text, option.keyword);
  double W = std::max(option.keyword.length(), text.length());
  int L = option.keyword.length();
  double dist_term = (W * C == 0) ? 0.0 : dist / (W * C);
  double cost = dist_term - (L == 0 ? 0 : option.beta * (P / L)) +
                (option.gamma * text.length() / W);
  return cost;
}

Cat::Cat()
    : state_(CatState::NORMAL),
      counter_(0),
      last_interact_(std::chrono::system_clock::now()) {}

void Cat::Interact() {
  auto t = std::chrono::system_clock::now();
  auto d = t - last_interact_;
  if (d >= std::chrono::minutes(5)) {
    state_ = CatState::CRYING;
    counter_ = 0;
  } else {
    if (state_ == CatState::NORMAL) {
      if (++counter_ >= 3) {
        state_ = CatState::SMILE;
        counter_ = 0;
      }
    } else if (state_ == CatState::SMILE) {
      if (++counter_ >= 5) {
        state_ = CatState::HAPPY;
        counter_ = 0;
      }
    } else if (state_ == CatState::HAPPY) {
      if (++counter_ >= 10) {
        state_ = CatState::KISSING;
        counter_ = 0;
      }
    } else if (state_ == CatState::KISSING) {
      if (++counter_ >= 2) {
        state_ = CatState::NORMAL;
        counter_ = 0;
      }
    } else if (state_ == CatState::WRY) {
      if (++counter_ >= 3) {
        state_ = CatState::NORMAL;
        counter_ = 0;
      }
    } else if (state_ == CatState::POUTING) {
      if (++counter_ >= 3) {
        state_ = CatState::WRY;
        counter_ = 0;
      }
    } else if (state_ == CatState::CRYING) {
      if (++counter_ >= 3) {
        state_ = CatState::POUTING;
        counter_ = 0;
      }
    }
  }
  last_interact_ = t;
}

std::string Cat::get_emoji() const {
  if (state_ == CatState::NORMAL) {
    return u8"🐱";
  } else if (state_ == CatState::SMILE) {
    return u8"😺";
  } else if (state_ == CatState::HAPPY) {
    return u8"😸";
  } else if (state_ == CatState::KISSING) {
    return u8"😽";
  } else if (state_ == CatState::WRY) {
    return u8"😼";
  } else if (state_ == CatState::POUTING) {
    return u8"😾";
  } else if (state_ == CatState::CRYING) {
    return u8"😿";
  }
  return "";
}

size_t utf8_codepoint_count(const std::string& s) {
  size_t count = 0;
  for (unsigned char c : s) {
    if ((c & 0xC0) != 0x80) {
      ++count;
    }
  }
  return count;
}

std::string utf8_prefix(const std::string& s, size_t max_codepoints) {
  size_t count = 0;
  size_t byte_pos = 0;
  while (byte_pos < s.size()) {
    unsigned char c = static_cast<unsigned char>(s[byte_pos]);
    if ((c & 0xC0) != 0x80) {
      if (count == max_codepoints) {
        break;
      }
      ++count;
    }
    ++byte_pos;
  }
  return s.substr(0, byte_pos);
}

std::string pad_right_utf8(const std::string& s, size_t target_width) {
  size_t width = utf8_codepoint_count(s);
  if (width >= target_width) {
    return s;
  }
  return s + std::string(target_width - width, ' ');
}

std::string pad_left_utf8(const std::string& s, size_t target_width) {
  size_t width = utf8_codepoint_count(s);
  if (width >= target_width) {
    return s;
  }
  return std::string(target_width - width, ' ') + s;
}

std::string abbreviate(const std::string& str, size_t length) {
  std::string s = trim(str);
  if (length < 3) {
    return utf8_prefix(s, length);
  }

  if (utf8_codepoint_count(s) <= length) {
    return s;
  }

  size_t content_length = length - 3;
  return utf8_prefix(s, content_length) + "...";
}

std::string format_completion_item(const std::string& symbol,
                                   const std::string& label,
                                   const std::string& detail,
                                   size_t symbol_width, size_t label_width,
                                   size_t detail_width) {
  size_t label_max = label_width > 3 ? label_width - 3 : label_width;
  std::string fmt_symbol = pad_left_utf8(symbol, symbol_width);
  std::string fmt_label = pad_right_utf8(abbreviate(label, label_max), label_width);
  std::string fmt_detail = pad_left_utf8(abbreviate(detail, detail_width), detail_width);
  return " " + fmt_symbol + "  " + fmt_label + " " + fmt_detail;
}
