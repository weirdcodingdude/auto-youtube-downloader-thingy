update :: () {
    if global_state.active_link_text {
        x0, y0, x1, y1 := get_download_button_rect();
        global_state.is_hovering_download_button = is_point_inside_rect(global_state.mouse_screen_position, x0, y0, x1, y1);
    }

    if global_state.is_hovering_download_button && is_key_just_pressed(.LMB) {
        download_video(global_state.active_link_text);
    }
}