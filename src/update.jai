update :: () {
    update_dependencies();
    update_thumbnail();
    update_download_button();
    clean_up_finished_download();
}

#scope_file

update_download_button :: () {
    if global_state.active_link_text {
        x0, y0, x1, y1 := get_download_button_rect();
        global_state.is_hovering_download_button = is_point_inside_rect(global_state.mouse_screen_position, x0, y0, x1, y1);
    }

    if global_state.is_hovering_download_button && is_key_just_pressed(.LMB) && !global_state.current_download {
        if global_state.download_error_message {
            global_state.download_error_message = "";
        }
        global_state.current_download = download_video(global_state.active_link_text);
    }
}

clean_up_finished_download :: () {
    if global_state.current_download && download_finished(global_state.current_download) {
        if !global_state.current_download.success {
            if global_state.download_error_message {
                global_state.download_error_message = "";
            }
            global_state.download_error_message = get_download_error_message(global_state.current_download.error);
        }

        free(global_state.current_download);
        global_state.current_download = null;
    }
}