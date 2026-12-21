#import "Basic";
#import "Process";
#import "String";

DOWNLOADS_DIRECTORY :: "downloads";
THIRDPARTY_DIRECTORY :: "thirdparty";

YTDLP\      _PATH :: #run tprint("%/yt-dlp.exe",  THIRDPARTY_DIRECTORY);
YTDLP_CONFIG_PATH :: #run tprint("%/yt-dlp.conf", ASSET_DIRECTORY);
DENO\       _PATH :: #run tprint("%/deno.exe",    THIRDPARTY_DIRECTORY);

DownloadResult :: struct {
    success : bool;
    file_path : string;
    error : string;
}

free :: free_download_result;
free_download_result :: (using source : *DownloadResult) {
    push_allocator(context.default_allocator);

    if file_path {
        free(file_path);
    }
    if error {
        free(error);
    }

    free(source);
}

// result should be freed if called with default_allocator
download_video :: (video_id : string) -> DownloadResult {
    url := tprint("https://www.youtube.com/watch?v=%", video_id);

    request_result, request_output, request_errors := run_command(
        YTDLP_PATH,
        "--ignore-config",
        "--config-locations", YTDLP_CONFIG_PATH,
        "--ffmpeg-location", THIRDPARTY_DIRECTORY,
        "--js-runtimes", tprint("deno:%", DENO_PATH),
        "--encoding", "utf-8",
        "--no-playlist",
        "--print", "after_move:filepath",
        "-P", DOWNLOADS_DIRECTORY,
        "--", url,
        capture_and_return_output = true
    );

    defer free(request_output);
    defer free(request_errors);

    {
        using download_result : DownloadResult;

        success = request_result.type == .EXITED && request_result.exit_code == 0;

        if success {
            file_path = copy_string(trim(request_output));
        } else if request_result.type == .EXITED {
            error = copy_string(trim(request_errors));
        } else {
            error = sprint("% shat its pants", YTDLP_PATH);
        }

        return download_result;
    }
}