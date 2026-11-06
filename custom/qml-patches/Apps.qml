pragma Singleton

import Quickshell
import Caelestia.Config
import Caelestia.Models
import qs.utils

Searcher {
    id: root

    function launch(entry: DesktopEntry): void {
        appDb.incrementFrequency(entry.id);

        if (entry.runInTerminal)
            Quickshell.execDetached({
                command: [...GlobalConfig.general.apps.terminal, `${Quickshell.shellDir}/assets/wrap_term_launch.sh`, ...entry.command],
                workingDirectory: entry.workingDirectory
            });
        else
            entry.execute();
    }

    function search(search: string): var {
        const prefix = GlobalConfig.launcher.specialPrefix;

        if (search.startsWith(`${prefix}i `)) {
            keys = ["id", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}c `)) {
            keys = ["categories", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}d `)) {
            keys = ["comment", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}e `)) {
            keys = ["execString", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}w `)) {
            keys = ["startupClass", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}g `)) {
            keys = ["genericName", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}k `)) {
            keys = ["keywords", "name"];
            weights = [0.9, 0.1];
        } else {
            // Default search now matches name, generic name, comments/descriptions, keywords, and categories!
            keys = ["name", "genericName", "comment", "keywords", "categories"];
            weights = [1.0, 0.8, 0.6, 0.5, 0.4];

            if (!search.startsWith(`${prefix}t `)) {
                if (!search.trim()) {
                    // Empty search -> strictly alphabetical order (A-Z)
                    return dedupe([...list].sort((a, b) => (a.name || "").localeCompare(b.name || "", undefined, { sensitivity: "base" })).map(e => e.entry));
                }
                return dedupe(query(search).map(e => e.entry));
            }
        }

        const results = dedupe(query(search.slice(prefix.length + 2)).map(e => e.entry));
        if (search.startsWith(`${prefix}t `))
            return results.filter(a => a.runInTerminal);
        return results;
    }

    function dedupe(entries: var): var {
        if (!entries || !entries.length)
            return [];
        const seen = new Set();
        const res = [];
        for (const e of entries) {
            if (e && e.id && !seen.has(e.id)) {
                seen.add(e.id);
                res.push(e);
            }
        }
        return res;
    }

    function selector(item: var): string {
        return keys.map(k => (item && item[k]) ? item[k] : "").join(" ");
    }

    // Default keys and weights for initial Finder and fuzzy indexing
    keys: ["name", "genericName", "comment", "keywords", "categories"]
    weights: [1.0, 0.8, 0.6, 0.5, 0.4]

    list: appDb.apps
    useFuzzy: GlobalConfig.launcher.useFuzzy.apps

    AppDb {
        id: appDb

        path: `${Paths.state}/apps.sqlite`
        favouriteApps: GlobalConfig.launcher.favouriteApps
        entries: DesktopEntries.applications.values.filter(a => !Strings.testRegexList(GlobalConfig.launcher.hiddenApps, a.id))
    }
}
