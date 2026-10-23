    set sep to character id 9
    set nl to character id 10
    tell application id "com.brave.Browser"
        set out to ""
        repeat with w in (every window)
            set wid to id of w
            set us to URL of every tab of w
            set ts to title of every tab of w
            repeat with i from 1 to count of us
                set u to item i of us
                if u starts with "https://open.spotify.com" then set out to out & (wid as text) & sep & (i as text) & sep & (item i of ts) & sep & u & nl
            end repeat
        end repeat
        return out
    end tell
