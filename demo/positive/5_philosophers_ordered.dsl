/* Three dining philosophers, each eating twice.  Philosophers 0 and 1 take
   their left fork, then their right fork.  Philosopher 2 takes the fork
   with the smaller number first (f0 before f2), which breaks the cycle:
   all forks are acquired in the global order f0 < f1 < f2. */
f0 := create_lock(); f1 := create_lock(); f2 := create_lock();
meals := 0;
p1 := spawn {
  i := 0;
  while i < 2 do { lock f1; lock f2; meals := meals + 1; unlock f2; unlock f1; i := i + 1 }
};
p2 := spawn {
  i := 0;
  while i < 2 do { lock f0; lock f2; meals := meals + 1; unlock f2; unlock f0; i := i + 1 }
};
i := 0;
while i < 2 do { lock f0; lock f1; meals := meals + 1; unlock f1; unlock f0; i := i + 1 };
join p1;
join p2
