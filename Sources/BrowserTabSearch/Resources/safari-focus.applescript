on run argv
	set w to (item 1 of argv) as integer
	set t to (item 2 of argv) as integer
	tell application "Safari"
		set current tab of window w to tab t of window w
		set index of window w to 1
		activate
	end tell
end run
