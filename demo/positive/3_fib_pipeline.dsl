/* Producer / consumer pipeline over a one-slot buffer.
   The producer generates the Fibonacci numbers F(0), F(1), ... and puts
   each one in slot; the consumer takes them out and adds them to sum.
   Every access to the buffer (slot, full) happens under the lock m.
   When the buffer is full (or empty) the thread releases the lock and tries
   again later (busy waiting). */
m := create_lock();
n := 10;
slot := 0;
full := 0;
sum := 0;
producer := spawn {
  a := 0; b := 1; k := 0;
  while k < n do {
    lock m;
    if full = 0 then {
      slot := a; full := 1;
      c := a + b; a := b; b := c; k := k + 1
    } else { skip };
    unlock m
  }
};
consumer := spawn {
  j := 0;
  while j < n do {
    lock m;
    if full = 1 then { sum := sum + slot; full := 0; j := j + 1 } else { skip };
    unlock m
  }
};
join producer;
join consumer
