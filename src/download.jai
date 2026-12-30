OUTPUT_BUFFER_SIZE :: 4096;
MAX_STAGES :: 4;
// TODO: change to OS videos folder
DOWNLOADS_DIRECTORY :: "downloads";
THIRDPARTY_DIRECTORY :: "thirdparty";

YTDLP\      _PATH :: #run tprint("%/yt-dlp.exe",  THIRDPARTY_DIRECTORY);
YTDLP_CONFIG_PATH :: #run tprint("%/yt-dlp.conf", ASSET_DIRECTORY);
DENO\       _PATH :: #run tprint("%/deno.exe",    THIRDPARTY_DIRECTORY);

DownloadResult :: struct {
    success : bool;
    file_path : string;
    error : string;
    video_id : string;
    progress : [MAX_STAGES]float;
    stage_count : s64;
    status : DownloadStatus;
    format_id : string;

    thread : Thread;
}

DownloadStatus :: enum {
    STARTING;
    FETCHING_INFO;
    SOLVING_CHALLENGE;
    DOWNLOADING;
    MERGING;
}

OutputStream :: struct {
    line : [..]u8;
    text : String_Builder;
}

free_download_result :: (using source : *DownloadResult) {
    thread_is_done(*thread, -1);
    thread_deinit(*thread);

    free(video_id);
    free(format_id);
    if file_path {
        free(file_path);
    }
    if error {
        free(error);
    }

    free(source);
}

download_video :: (video_id : string) -> *DownloadResult, bool {
    if !compare_and_swap(*global_state.is_downloading, false, true) {
        return null, false;
    }

    download := New(DownloadResult);

    download.video_id = copy_string(video_id);

    if !thread_init(*download.thread, download_thread_proc) {
        free(download.video_id);
        free(download);
        compare_and_swap(*global_state.is_downloading, true, false);

        return null, false;
    }

    download.thread.data = download;
    thread_start(*download.thread);

    return download, true;
}

download_finished :: inline (download : *DownloadResult) -> bool {
    return thread_is_done(*download.thread);
}

get_download_status_name :: inline (source : DownloadStatus) -> string {
    if #complete source == {
        case .STARTING;          return "Starting";
        case .FETCHING_INFO;     return "Fething metainfo";
        case .SOLVING_CHALLENGE; return "Bypassing YouTube security";
        case .DOWNLOADING;       return "Downloading";
        case .MERGING;           return "FFmpegging";
    }
}

get_download_error_message :: (error : string) -> string {
    if find_index_from_left(error, "not a bot") >= 0 {
        return "YouTube thinks you are a bot. Try again later.";
    }

    return "Unknown error - I fucked up, sorry.";
}

#scope_file

consume_output :: (stream : *OutputStream, chunk : string, download : *DownloadResult) {
    for chunk {
        if it != #char "\n" {
            array_add(*stream.line, it);

            continue;
        }

        line := trim(cast(string) stream.line);

        if begins_with(line, "progress:") {
            download.status = .DOWNLOADING;

            rest := trim(advance(line, "progress:".count));
            space := find_index_from_left(rest, #char " ");

            if space >= 0 {
                id := slice(rest, 0, space);

                if id != download.format_id && download.stage_count < MAX_STAGES {
                    free(download.format_id);

                    download.format_id = copy_string(id);
                    download.stage_count += 1;
                }

                fragment_index, ok0, after_index := string_to_float(trim(advance(rest, space + 1)));
                fragment_count, ok1, after_count := string_to_float(trim(after_index));
                percent, ok2 := string_to_float(trim(after_count));

                if ok1 && fragment_count > 0 {
                    percent = 100 * fragment_index / fragment_count;
                    ok2 = true;
                }

                if ok2 && id == download.format_id {
                    download.progress[download.stage_count - 1] = percent;
                }
            }
        } else if begins_with(line, "filepath:") {
            free(download.file_path);

            download.file_path = copy_string(advance(line, "filepath:".count));
        } else {
            if begins_with(line, "[youtube]")      then download.status = .FETCHING_INFO;
            if begins_with(line, "[youtube] [jsc") then download.status = .SOLVING_CHALLENGE;
            if begins_with(line, "[Merger]")       then download.status = .MERGING;

            append(*stream.text, line);
            append(*stream.text, "\n");
        }

        stream.line.count = 0;
    }
}

download_thread_proc :: (used_thread : *Thread) -> s64 {
    using download_result := cast(*DownloadResult) used_thread.data;

    url := tprint("https://www.youtube.com/watch?v=%", video_id);

    process : Process;
    started := create_process(
        *process,
        YTDLP_PATH,
        "--ignore-config",
        "--config-locations", YTDLP_CONFIG_PATH,
        "--ffmpeg-location", THIRDPARTY_DIRECTORY,
        "--js-runtimes", tprint("deno:%", DENO_PATH),
        "--encoding", "utf-8",
        "--no-playlist",
        "--print", "after_move:filepath:%(filepath)s",
        "--no-quiet",
        "--progress",
        "--newline",
        "--color", "never",
        "--progress-template", "download:progress:%(info.format_id)s %(progress.fragment_index|0)s %(progress.fragment_count|0)s %(progress._percent_str)s",
        "-P", DOWNLOADS_DIRECTORY,
        "--", url,
        capture_and_return_output = true
    );

    if started {
        output, errors : OutputStream;
        output_buffer, error_buffer : [OUTPUT_BUFFER_SIZE]u8;

        while true {
            ok, output_bytes, error_bytes := read_from_process(*process, output_buffer, error_buffer, 69);

            consume_output(*output, to_string(output_buffer.data, output_bytes), download_result);
            consume_output(*errors, to_string(error_buffer.data, error_bytes), download_result);

            if !ok then break;
        }

        consume_output(*output, "\n", download_result);
        consume_output(*errors, "\n", download_result);

        _, process_result := get_process_result(*process);
        deinit(*process);

        output_text := builder_to_string(*output.text);
        error_text := builder_to_string(*errors.text);

        defer {
            free(output_text);
            free(error_text);
            array_free(output.line);
            array_free(errors.line);
        }

        success = process_result.type == .EXITED && process_result.exit_code == 0;

        if !success && process_result.type == .EXITED {
            error = copy_string(trim(error_text));
        } else if !success {
            error = sprint("% shat its pants", YTDLP_PATH);
        }
    } else {
        error = sprint("failed to start %", YTDLP_PATH);
    }

    compare_and_swap(*global_state.is_downloading, true, false);

    return 0;
}