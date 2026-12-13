a := create_lock(); b := create_lock();
t := spawn { i := 0; while i < 3 do { lock a; lock b; unlock b; unlock a; i := i + 1 } };
j := 0; while j < 3 do { lock b; lock a; unlock a; unlock b; j := j + 1 };
join t
