#include <cassert>
#include <iostream>
#include <string>
#include <vector>

#include "lfu.h"
#include "paw.h"

namespace {

struct IntHash {
  size_t operator()(int k) const { return std::hash<int>()(k); }
};

void test_lfu_put_get_and_evict() {
  LFU<int, std::string, IntHash, 2> cache;
  assert(!cache.has_value(1));

  cache.put(1, "one");
  cache.put(2, "two");
  assert(cache.has_value(1));
  assert(cache.has_value(2));

  // Access key 1 so its frequency becomes 2 while key 2 stays at frequency 1.
  assert(cache.get(1) == "one");

  // Inserting key 3 at capacity should evict key 2 (lowest frequency).
  cache.put(3, "three");
  assert(cache.has_value(1));
  assert(!cache.has_value(2));
  assert(cache.has_value(3));
  assert(cache.get(3) == "three");
}

void test_lfu_remove_with_frequency_gap() {
  LFU<int, std::vector<int>, IntHash, 2> cache;
  cache.put(1, {10, 20});
  cache.put(2, {30});

  // Promote key 1 to frequency 3.
  assert(cache.get(1).size() == 2);
  assert(cache.get(1).size() == 2);

  // Remove key 2 (the only entry at min_freq = 1), leaving a frequency gap to 3.
  cache.remove(2);
  assert(!cache.has_value(2));
  assert(cache.has_value(1));

  // Re-insert key 3, then key 4 at capacity to trigger eviction safely.
  cache.put(3, {40});
  cache.put(4, {50});
  assert(cache.has_value(1));
  assert(!cache.has_value(3));
  assert(cache.has_value(4));
}

void test_lfu_clear_resets_state() {
  LFU<CacheKey, std::vector<int>, HashCacheKey, 4> cache;
  CacheKey k1{1, 10, 2};
  CacheKey k2{1, 10, 3};

  cache.put(k1, {1});
  cache.put(k2, {2});
  assert(cache.has_value(k1));
  assert(cache.has_value(k2));

  cache.clear();
  assert(!cache.has_value(k1));
  assert(!cache.has_value(k2));

  cache.put(k1, {99});
  assert(cache.has_value(k1));
  assert(cache.get(k1).size() == 1);
  assert(cache.get(k1)[0] == 99);
}

}  // namespace

int main() {
  test_lfu_put_get_and_evict();
  test_lfu_remove_with_frequency_gap();
  test_lfu_clear_resets_state();
  std::cout << "ALL_CPP_TESTS_PASSED\n";
  return 0;
}
