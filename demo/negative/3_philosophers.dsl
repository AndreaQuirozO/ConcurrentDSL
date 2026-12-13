/* Three dining philosophers, each takes the left fork, then the right fork.
   If all three take their left fork at the same time, nobody can take a
   right fork: the waits form the cycle f0 -> f1 -> f2 -> f0. */
f0 := create_lock(); f1 := create_lock(); f2 := create_lock();
meals := 0;
p1 := spawn { lock f1; lock f2; meals := meals + 1; unlock f2; unlock f1 };
p2 := spawn { lock f2; lock f0; meals := meals + 1; unlock f0; unlock f2 };
lock f0; lock f1; meals := meals + 1; unlock f1; unlock f0;
join p1;
join p2
