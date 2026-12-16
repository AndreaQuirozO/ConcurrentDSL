/* Well typed and deadlock free, yet not guaranteed to terminate.  Main spins
   until the worker sets flag.  If the scheduler never runs the worker (an
   unfair scheduler), main loops forever.  Deadlock freedom is a safety
   property ("never stuck"); termination would need fairness, which the
   type system does not assume. */
flag := 0;
t := spawn { flag := 1 };
while flag = 0 do { skip };
join t
