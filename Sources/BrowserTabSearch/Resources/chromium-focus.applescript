on run argv
	set appName to item 1 of argv
	set w to (item 2 of argv) as integer
	set t to (item 3 of argv) as integer
	using terms from application "Google Chrome"
		tell application appName
			set active tab index of window w to t
			set index of window w to 1
			activate
		end tell
	end using terms from
end run
