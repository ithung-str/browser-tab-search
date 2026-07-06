on run
	set fieldSep to character id 31
	set rowSep to character id 30
	set output to {}
	tell application "Safari"
		repeat with w from 1 to count of windows
			repeat with t from 1 to count of tabs of window w
				set theTitle to name of tab t of window w
				if theTitle is missing value then set theTitle to ""
				set theURL to URL of tab t of window w
				if theURL is missing value then set theURL to ""
				set end of output to (w as text) & fieldSep & (t as text) & fieldSep & theTitle & fieldSep & theURL
			end repeat
		end repeat
	end tell
	set AppleScript's text item delimiters to rowSep
	return output as text
end run
