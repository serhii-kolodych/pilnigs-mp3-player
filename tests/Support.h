#import "LibraryWindowController.h"
#import "AudioEditorWindowController.h"
#import "WaveformView.h"

extern int checks;
#define Check(...) do { \
    checks++; \
    if (!(__VA_ARGS__)) { \
        fprintf(stderr, "%s:%d failed: %s\n", __FILE__, __LINE__, #__VA_ARGS__); \
        exit(1); \
    } \
} while (0)

void TestEditing(NSURL *source, NSURL *root);
void TestWorkspace(PlayerController *player, LibraryWindowController *library,
                   HistoryManager *history, NSURL *captures);
