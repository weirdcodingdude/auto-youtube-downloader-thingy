TEST_URL :: "https://www.youtube.com/watch?v=dQw4w9WgXcQ";

main :: () {
    initialize_all();

    download_video(TEST_URL,, temp);
}

#scope_file

initialize_all :: () {
    set_working_directory(path_strip_filename(get_path_of_running_executable()));
}