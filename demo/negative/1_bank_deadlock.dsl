/* The classic transfer deadlock.  Each transfer locks the SOURCE account
   first and then the destination.  The teller moving A -> B locks A then B;
   main, moving B -> A, locks B then A.  If each grabs its first lock before
   the other grabs its second, both wait forever. */
lock_a := create_lock();
lock_b := create_lock();
acc_a := 100;
acc_b := 50;
teller := spawn {               /* moves 30 from A to B */
  lock lock_a; lock lock_b;
  acc_a := acc_a - 30; acc_b := acc_b + 30;
  unlock lock_b; unlock lock_a
};
lock lock_b; lock lock_a;       /* moves 20 from B to A */
acc_b := acc_b - 20; acc_a := acc_a + 20;
unlock lock_a; unlock lock_b;
join teller;
total := acc_a + acc_b
