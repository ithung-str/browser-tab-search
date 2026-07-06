on run argv
	set appName to item 1 of argv
	set fieldSep to character id 31
	set rowSep to character id 30
	set output to {}
	using terms from application "Google Chrome"
		tell application appName
			repeat with w from 1 to count of windows
				if mode of window w is not equal to "incognito" then
					repeat with t from 1 to count of tabs of window w
						set theTitle to title of tab t of window w
						if theTitle is missing value then set theTitle to ""
						set theURL to URL of tab t of window w
						if theURL is missing value then set theURL to ""
						set end of output to (w as text) & fieldSep & (t as text) & fieldSep & theTitle & fieldSep & theURL
					end repeat
				end if
			end repeat
		end tell
	end using terms from
	set AppleScript's text item delimiters to rowSep
	return output as text
end run
