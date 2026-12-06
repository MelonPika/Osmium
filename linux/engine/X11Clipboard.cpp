#include "X11Clipboard.h"

#include <cerrno>
#include <fcntl.h>
#include <spawn.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

namespace osmium::linux_desktop {

bool CopyTextToX11Clipboard(std::string_view text) {
    if (text.empty()) return false;

    // A memory-backed stdin avoids a broken pipe when xclip cannot start.
    const int fd = memfd_create("osmium-clipboard", MFD_CLOEXEC);
    if (fd < 0) return false;
    while (!text.empty()) {
        const ssize_t written = write(fd, text.data(), text.size());
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) {
            close(fd);
            return false;
        }
        text.remove_prefix(static_cast<size_t>(written));
    }

    posix_spawn_file_actions_t actions;
    if (lseek(fd, 0, SEEK_SET) < 0 || posix_spawn_file_actions_init(&actions) != 0) {
        close(fd);
        return false;
    }

    pid_t child;
    char program[] = "xclip", selection[] = "-selection", clipboard[] = "clipboard", input[] = "-i";
    char* const argv[] = {program, selection, clipboard, input, nullptr};
    const bool spawned = posix_spawn_file_actions_adddup2(&actions, fd, STDIN_FILENO) == 0 &&
        posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0) == 0 &&
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0) == 0 &&
        posix_spawnp(&child, program, &actions, nullptr, argv, environ) == 0;
    posix_spawn_file_actions_destroy(&actions);
    close(fd);
    if (!spawned) return false;

    // xclip claims the selection before its foreground process exits.
    // Its background owner exits naturally when the selection changes.
    int status;
    pid_t exited;
    do {
        exited = waitpid(child, &status, 0);
    } while (exited < 0 && errno == EINTR);
    return exited == child && WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

} // namespace osmium::linux_desktop
