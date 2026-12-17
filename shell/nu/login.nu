if ((^uwsm check may-start | complete | get "exit_code") == 0) {
	uwsm select;
	if ($env.LAST_EXIT_CODE == 0) {
		exec uwsm start default;
	} 
} 
