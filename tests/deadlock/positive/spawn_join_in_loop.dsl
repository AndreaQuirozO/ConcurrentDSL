x := 0; i := 0; a := create_lock();
while i < 3 do {
  t := spawn { lock a; x := x + 1; unlock a };
  lock a; x := x + 10; unlock a;
  join t;
  i := i + 1
}
