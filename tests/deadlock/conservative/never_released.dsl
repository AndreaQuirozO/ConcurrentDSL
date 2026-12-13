/* Never deadlocks, but main ends while holding a lock. */
a := create_lock(); lock a
