/* Regression test: the deadlock is only reachable after a long loop, so a
   depth-bounded search would miss it. */
a := create_lock(); b := create_lock(); i := 0;
while i < 60 do { i := i + 1 };
t := spawn { lock a; lock b; unlock b; unlock a };
lock b; lock a; unlock a; unlock b;
join t
