/* The same program as ../positive/2_fib_sum_locked.dsl WITHOUT the lock.
   It is well typed and deadlock free, but the read  s := total  and the
   write  total := s + a  of the two workers can interleave, so updates are
   lost and the final total depends on the schedule.  The type system
   guarantees deadlock freedom, NOT data-race freedom. */
n := 6;
total := 0;
even := spawn {
  a := 0; b := 1; k := 0; p := 0;
  while k < n do {
    if p = 0 then { s := total; total := s + a } else { skip };
    c := a + b; a := b; b := c; k := k + 1; p := 1 - p
  }
};
odd := spawn {
  a := 0; b := 1; k := 0; p := 0;
  while k < n do {
    if p = 1 then { s := total; total := s + a } else { skip };
    c := a + b; a := b; b := c; k := k + 1; p := 1 - p
  }
};
join even;
join odd
