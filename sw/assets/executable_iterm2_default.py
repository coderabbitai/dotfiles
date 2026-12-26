#!/usr/bin/env python3

import iterm2

async def main(connection):
    app = await iterm2.async_get_app(connection)
    all_profiles = await iterm2.PartialProfile.async_query(connection)
    for profile in all_profiles:
        if profile.name == "GruvboxDark":
            await profile.async_make_default()
            # set current profile
            full = await profile.async_get_full_profile()
            window = app.current_terminal_window
            if window and window.current_tab and window.current_tab.current_session:
                await window.current_tab.current_session.async_set_profile(full)
            return
    raise RuntimeError("GruvboxDark profile has not loaded in iTerm2. Open iTerm2 and retry.")

iterm2.run_until_complete(main)
