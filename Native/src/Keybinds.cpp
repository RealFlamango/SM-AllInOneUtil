#include "Core.h"
#include <shlobj.h>
#include <stdio.h>
#include <stdlib.h>
#include <map>
#include <string>
#include <vector>
#include "Keybinds.h"

namespace {

std::map<std::string, std::vector<int>> bindings;
bool loaded = false;

std::wstring findBindingsFile() {
    PWSTR roaming = nullptr;
    if (FAILED(SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr, &roaming))) return L"";
    std::wstring root = std::wstring(roaming) + L"\\Axolot Games\\Scrap Mechanic\\User\\";
    CoTaskMemFree(roaming);
    WIN32_FIND_DATAW entry;
    HANDLE handle = FindFirstFileW((root + L"User_*").c_str(), &entry);
    if (handle == INVALID_HANDLE_VALUE) return L"";
    std::wstring best;
    ULONGLONG bestTime = 0;
    do {
        std::wstring candidate = root + entry.cFileName + L"\\keybinds.json";
        WIN32_FILE_ATTRIBUTE_DATA data;
        if (!GetFileAttributesExW(candidate.c_str(), GetFileExInfoStandard, &data)) continue;
        ULONGLONG time = ((ULONGLONG)data.ftLastWriteTime.dwHighDateTime << 32) | data.ftLastWriteTime.dwLowDateTime;
        if (time > bestTime) {
            bestTime = time;
            best = candidate;
        }
    } while (FindNextFileW(handle, &entry));
    FindClose(handle);
    return best;
}

void parseAction(const std::string& text, size_t nameEnd, std::vector<int>& keys) {
    size_t open = text.find('[', nameEnd);
    if (open == std::string::npos) return;
    size_t close = text.find(']', open);
    if (close == std::string::npos) return;
    size_t cursor = open;
    while (true) {
        size_t start = text.find('{', cursor);
        if (start == std::string::npos || start > close) break;
        size_t end = text.find('}', start);
        if (end == std::string::npos) break;
        std::string entry = text.substr(start, end - start);
        cursor = end;
        if (entry.find("\"Alt\"") != std::string::npos || entry.find("\"Shift\"") != std::string::npos || entry.find("\"Ctrl\"") != std::string::npos) continue;
        size_t key = entry.find("\"K\"");
        if (key == std::string::npos) continue;
        size_t colon = entry.find(':', key);
        if (colon == std::string::npos) continue;
        keys.push_back(atoi(entry.c_str() + colon + 1));
    }
}

void load() {
    loaded = true;
    std::wstring path = findBindingsFile();
    if (path.empty()) return;
    FILE* file = nullptr;
    _wfopen_s(&file, path.c_str(), L"rb");
    if (!file) return;
    std::string text;
    char chunk[4096];
    size_t count;
    while ((count = fread(chunk, 1, sizeof(chunk), file)) > 0) text.append(chunk, count);
    fclose(file);
    const char* actions[] = { "Inventory", "Use", "Cancel", "Sprint", "PreviousCreateRotation", "NextCreateRotation" };
    for (const char* action : actions) {
        std::string needle = std::string("\"") + action + "\"";
        size_t found = text.find(needle);
        while (found != std::string::npos) {
            size_t after = found + needle.size();
            while (after < text.size() && (text[after] == ' ' || text[after] == '\t')) after++;
            if (after < text.size() && text[after] == ':') break;
            found = text.find(needle, found + 1);
        }
        if (found != std::string::npos) parseAction(text, found + needle.size(), bindings[action]);
    }
}

}

bool bindingDown(const char* action) {
    if (!loaded) load();
    auto found = bindings.find(action);
    if (found == bindings.end()) return false;
    for (int key : found->second) {
        if (GetAsyncKeyState(key) & 0x8000) return true;
    }
    return false;
}

bool bindingHasKey(const char* action, int key) {
    if (!loaded) load();
    auto found = bindings.find(action);
    if (found == bindings.end()) return false;
    for (int candidate : found->second) {
        if (candidate == key) return true;
    }
    return false;
}
