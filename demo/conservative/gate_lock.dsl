/* Rejected, yet it never deadlocks.  The two threads take a and b in
   opposite orders, but always inside the "gate" lock g, so they can never
   interleave inside the critical sections.  The type system only looks at
   the order of acquisitions (it needs level(a) < level(b) < level(a)), so
   it rejects the program: the system is sound but not complete. */
g := create_lock(); a := create_lock(); b := create_lock();
x := 0;
t := spawn { lock g; lock a; lock b; x := x + 1; unlock b; unlock a; unlock g };
lock g; lock b; lock a; x := x + 10; unlock a; unlock b; unlock g;
join t
