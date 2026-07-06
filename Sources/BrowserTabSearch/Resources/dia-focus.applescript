on run argv
	set w to (item 1 of argv) as integer
	set t to (item 2 of argv) as integer
	tell application "Dia"
		focus tab t of window w
		activate
	end tell
end run
