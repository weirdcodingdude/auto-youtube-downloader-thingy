update :: () {
    update_dependencies();
    update_thumbnail();
    update_download_button();
    update_auto_mode_button();
    update_check_interval_button();
    clean_up_finished_download();
    update_playlist();
}

#scope_file

update_download_button :: () {
    using global_state;

    if auto_mode_enabled then return;

    if active_link_text {
        x0, y0, x1, y1 := get_download_button_rect();
        is_hovering_download_button = is_point_inside_rect(mouse_screen_position, x0, y0, x1, y1);
    }

    if is_hovering_download_button && is_key_just_pressed(.LMB) && !current_download {
        if download_error_message {
            download_error_message = "";
        }
        current_download = download_video(active_link_text);
    }
}

update_auto_mode_button :: () {
    using global_state;

    x0, y0, x1, y1 := get_auto_mode_button_rect();
    is_hovering_auto_mode_button = is_point_inside_rect(mouse_screen_position, x0, y0, x1, y1);

    if is_hovering_auto_mode_button && is_key_just_pressed(.LMB) {
        auto_mode_enabled = !auto_mode_enabled;
        save_preferences();

        if auto_mode_enabled {
            if active_link_text && !current_download {
                active_link_text = "";
            }
        }
    }
}

update_check_interval_button :: () {
    using global_state;

    if !auto_mode_enabled then return;

    x0, y0, x1, y1 := get_auto_mode_button_rect(index = 1);
    is_hovering_check_interval_button = is_point_inside_rect(mouse_screen_position, x0, y0, x1, y1);

    if is_hovering_check_interval_button && is_key_just_pressed(.LMB) {
        toggle_check_interval(!is_key_pressed(.SHIFT));
        save_preferences();
    }
}

clean_up_finished_download :: () {
    using global_state;

    if current_download && download_finished(current_download) {
        playlist_handle_finished_download(current_download);

        if !current_download.success {
            if download_error_message {
                download_error_message = "";
            }
            download_error_message = get_download_error_message(current_download.error);
        }

        free_download_result(current_download);
        current_download = null;
    }
}