ASSET_DIRECTORY :: "asset";

window_should_close := false;

main :: () {
    initialize_all();

    last_frame_time := to_microseconds(current_time_monotonic());
    while !window_should_close {
        handle_input();
        update();
        render();

        clean_up();
    }
}

quit_app :: () {
    window_should_close = true;
}

#scope_file

initialize_all :: () {
    set_working_directory(path_strip_filename(get_path_of_running_executable()));

    #if !IS_RELEASE_BUILD {
        global_state.dependencies_check_stage = .CHECKED;
    }

    init_rendering();
    load_preferences_into_global();
}

clean_up :: () #expand {
    update_input_events();
    Simp.swap_buffers(window);
    reset_temporary_storage();
    
    global_state.time_micros = to_microseconds(current_time_monotonic());
    global_state.dt = clamp((global_state.time_micros - `last_frame_time) / 1_000_000.0, 0, MAX_DELTA_TIME);
    `last_frame_time = global_state.time_micros;
}