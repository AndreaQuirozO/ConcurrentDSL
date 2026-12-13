/* Sum of the first n Fibonacci numbers, F(0) + ... + F(n-1), split between
   two workers: one adds the terms with an even index, the other the terms
   with an odd index, into a shared total.  The read-modify-write of total
   is protected by the lock m, so no update is lost.
   (Compare with ../race/fib_sum_racy.dsl, which drops the lock.) */
n := 8;
total := 0;
m := create_lock();
even := spawn {
  a := 0; b := 1; k := 0; p := 0;
  while k < n do {
    if p = 0 then { lock m; s := total; total := s + a; unlock m } else { skip };
    c := a + b; a := b; b := c; k := k + 1; p := 1 - p
  }
};
odd := spawn {
  a := 0; b := 1; k := 0; p := 0;
  while k < n do {
    if p = 1 then { lock m; s := total; total := s + a; unlock m } else { skip };
    c := a + b; a := b; b := c; k := k + 1; p := 1 - p
  }
};
join even;
join odd
