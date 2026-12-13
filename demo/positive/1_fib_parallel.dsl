/* Parallel Fibonacci: fib(n) = fib(n-1) + fib(n-2).
   Two workers compute fib(n-1) and fib(n-2) at the same time; main joins
   both and adds the results.  No locks are needed: each worker writes its
   own result cell (r1, r2), which existed before the spawn and is therefore
   shared with main.  The workers' a, b, c, i are allocated by the workers
   themselves, so they are private. */
n := 15;
r1 := 0;
r2 := 0;
w1 := spawn {
  a := 0; b := 1; i := 0;
  while i < n - 1 do { c := a + b; a := b; b := c; i := i + 1 };
  r1 := a
};
w2 := spawn {
  a := 0; b := 1; i := 0;
  while i < n - 2 do { c := a + b; a := b; b := c; i := i + 1 };
  r2 := a
};
join w1;
join w2;
fib := r1 + r2
