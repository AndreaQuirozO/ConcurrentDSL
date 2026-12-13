/* Hand-over-hand (lock coupling) along a chain a < b < c, in two threads. */
a := create_lock(); b := create_lock(); c := create_lock();
t := spawn { lock a; lock b; unlock a; lock c; unlock b; unlock c };
lock a; lock b; unlock a; lock c; unlock b; unlock c;
join t
