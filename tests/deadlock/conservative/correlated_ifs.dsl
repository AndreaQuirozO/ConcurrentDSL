/* Locks and unlocks under the same condition: safe, but the branches of the
   first if end with different held locks, so the program is rejected. */
a := create_lock(); x := 1;
if x > 0 then { lock a } else { skip };
if x > 0 then { unlock a } else { skip }
