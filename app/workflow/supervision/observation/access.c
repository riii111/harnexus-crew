#include <unistd.h>

int crew_document_readable(const char *path) {
    return access(path, R_OK) == 0;
}
