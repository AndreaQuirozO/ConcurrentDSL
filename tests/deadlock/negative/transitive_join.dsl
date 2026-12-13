/* main holds a while joining t, which joins u, which needs a. */
a := create_lock(); lock a;
t := spawn { u := spawn { lock a; unlock a }; join u };
join t; unlock a
