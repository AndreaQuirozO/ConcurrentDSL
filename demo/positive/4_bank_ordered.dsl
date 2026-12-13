/* Two bank tellers transfer money in opposite directions between accounts
   A and B.  Each transfer locks both accounts, ALWAYS in the same order
   (A before B), whatever the direction of the transfer.  The type checker
   infers level(lock_a) < level(lock_b) and accepts the program. */
lock_a := create_lock();
lock_b := create_lock();
acc_a := 100;
acc_b := 50;
teller := spawn {               /* moves 30 from A to B */
  lock lock_a; lock lock_b;
  acc_a := acc_a - 30; acc_b := acc_b + 30;
  unlock lock_b; unlock lock_a
};
lock lock_a; lock lock_b;       /* moves 20 from B to A */
acc_b := acc_b - 20; acc_a := acc_a + 20;
unlock lock_b; unlock lock_a;
join teller;
total := acc_a + acc_b
