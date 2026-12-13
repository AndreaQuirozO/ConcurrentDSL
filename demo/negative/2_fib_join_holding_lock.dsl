/* A worker computes fib(n) and publishes it in result under the lock m.
   Main "protects" result by taking m BEFORE waiting for the worker.  If main
   gets m first, the worker can never publish, so it never terminates, and
   main waits for it forever: the lock and the join form a cycle. */
m := create_lock();
n := 10;
result := 0;
worker := spawn {
  a := 0; b := 1; i := 0;
  while i < n do { c := a + b; a := b; b := c; i := i + 1 };
  lock m; result := a; unlock m
};
lock m;
join worker;
fib := result;
unlock m
