pragma Singleton

import Quickshell
import Caelestia.Config
import Caelestia.Models
import qs.utils

Searcher {
    id: root

    signal openSystemApps()

    readonly property var systemAppIds: [
        "btop",
        "cmake-gui",
        "footclient",
        "foot-server",
        "htop",
        "lstopo",
        "micro",
        "network.cycles.wdisplays",
        "org.freedesktop.IBus.Setup",
        "org.gnome.ColorProfileViewer",
        "org.gnome.Loupe",
        "org.gnome.Nautilus",
        "org.rncbc.qtractor",
        "qv4l2",
        "qvidcap",
        "xfce4-about"
    ]

    function isSystemApp(id: string): bool {
        if (!id) return false;
        const clean = id.replace(/\.desktop$/, "");
        return root.systemAppIds.includes(clean);
    }

    function launch(entry: DesktopEntry): void {
        if (entry.id === "systemapps" || entry.id === "systemapps.desktop") {
            root.openSystemApps();
            return;
        }

        appDb.incrementFrequency(entry.id);

        if (entry.runInTerminal)
            Quickshell.execDetached({
                command: [...GlobalConfig.general.apps.terminal, `${Quickshell.shellDir}/assets/wrap_term_launch.sh`, ...entry.command],
                workingDirectory: entry.workingDirectory
            });
        else
            entry.execute();
    }

    function getWords(str: string): var {
        if (!str)
            return [];
        return str.toLowerCase().split(/[\s;,:.\-_/\\()\[\]{}"]+/).filter(Boolean);
    }

    function matchField(val: string, term: string, weights: var): real {
        if (!val || !term)
            return 0;
        const valLower = val.toLowerCase();
        const t = term.toLowerCase();

        if (valLower === t)
            return weights.exact;

        const words = getWords(valLower);
        if (words.includes(t))
            return weights.word;

        if (valLower.startsWith(t))
            return weights.prefix;

        if (words.some(w => w.startsWith(t)))
            return weights.wordPrefix;

        // Substring match: require >= 3 chars to prevent single/double letter false positives
        if (t.length >= 3 && valLower.includes(t))
            return weights.sub;

        return 0;
    }

    function scoreApp(app: var, terms: var, targetField: string): real {
        let totalScore = 0;

        for (const t of terms) {
            let termScore = 0;

            if (targetField) {
                const val = (app && app[targetField]) ? String(app[targetField]) : "";
                termScore = matchField(val, t, {
                    exact: 1000,
                    word: 800,
                    prefix: 600,
                    wordPrefix: 500,
                    sub: 200
                });
            } else {
                const sName = matchField(app.name, t, {
                    exact: 1200,
                    word: 1000,
                    prefix: 850,
                    wordPrefix: 750,
                    sub: 300
                });
                const sGeneric = matchField(app.genericName, t, {
                    exact: 650,
                    word: 600,
                    prefix: 500,
                    wordPrefix: 450,
                    sub: 250
                });
                const sKeywords = matchField(app.keywords, t, {
                    exact: 500,
                    word: 450,
                    prefix: 400,
                    wordPrefix: 350,
                    sub: 200
                });
                const sId = matchField(app.id, t, {
                    exact: 400,
                    word: 350,
                    prefix: 350,
                    wordPrefix: 300,
                    sub: 200
                });
                const sComment = matchField(app.comment, t, {
                    exact: 300,
                    word: 200,
                    prefix: 150,
                    wordPrefix: 150,
                    sub: 80
                });
                const sCategories = matchField(app.categories, t, {
                    exact: 150,
                    word: 120,
                    prefix: 100,
                    wordPrefix: 90,
                    sub: 50
                });

                termScore = Math.max(sName, sGeneric, sKeywords, sId, sComment, sCategories);
            }

            if (termScore <= 0)
                return 0;

            totalScore += termScore;
        }

        return totalScore;
    }

    function search(searchStr: string): var {
        const prefix = GlobalConfig.launcher.specialPrefix || "?";
        let q = (searchStr || "").trim();
        let targetField = "";
        let terminalOnly = false;

        if (q.startsWith(`${prefix}i `)) {
            targetField = "id";
            q = q.slice(prefix.length + 2).trim();
        } else if (q.startsWith(`${prefix}c `)) {
            targetField = "categories";
            q = q.slice(prefix.length + 2).trim();
        } else if (q.startsWith(`${prefix}d `)) {
            targetField = "comment";
            q = q.slice(prefix.length + 2).trim();
        } else if (q.startsWith(`${prefix}e `)) {
            targetField = "execString";
            q = q.slice(prefix.length + 2).trim();
        } else if (q.startsWith(`${prefix}w `)) {
            targetField = "startupClass";
            q = q.slice(prefix.length + 2).trim();
        } else if (q.startsWith(`${prefix}g `)) {
            targetField = "genericName";
            q = q.slice(prefix.length + 2).trim();
        } else if (q.startsWith(`${prefix}k `)) {
            targetField = "keywords";
            q = q.slice(prefix.length + 2).trim();
        } else if (q.startsWith(`${prefix}t`)) {
            terminalOnly = true;
            q = q.slice(prefix.length + 1).trim();
        }

        if (!list || !list.length)
            return [];

        const actionPrefix = GlobalConfig.launcher.actionPrefix || ">";
        const isSystemApps = q.toLowerCase().startsWith(`${actionPrefix}systemapps`) || q.toLowerCase().startsWith(`${actionPrefix}system`);

        if (isSystemApps) {
            const filterText = q.replace(new RegExp(`^\\${actionPrefix}(systemapps|system)\\s*`, "i"), "").trim().toLowerCase();
            const sysItems = [...list].filter(a => a && a.entry && root.isSystemApp(a.entry.id));

            if (!filterText) {
                sysItems.sort((a, b) =>
                    (a.name || "").localeCompare(b.name || "", undefined, { sensitivity: "base" })
                );
                return dedupe(sysItems.map(a => a.entry));
            }

            const filterTerms = filterText.split(/\s+/).filter(Boolean);
            const scoredSys = [];
            for (const item of sysItems) {
                const score = scoreApp(item, filterTerms, "");
                if (score > 0)
                    scoredSys.push({ score: score, item: item });
            }
            scoredSys.sort((a, b) => {
                if (b.score !== a.score)
                    return b.score - a.score;
                return (a.item.name || "").localeCompare(b.item.name || "", undefined, { sensitivity: "base" });
            });
            return dedupe(scoredSys.map(s => s.item.entry));
        }

        // For normal searches, exclude all systemAppIds
        const activeList = [...list].filter(a => a && a.entry && !root.isSystemApp(a.entry.id));

        // When query is empty -> strictly alphabetical A-Z order by name
        if (!q) {
            const sorted = activeList.sort((a, b) =>
                (a.name || "").localeCompare(b.name || "", undefined, { sensitivity: "base" })
            );
            if (terminalOnly)
                return dedupe(sorted.filter(a => a.entry && a.entry.runInTerminal).map(a => a.entry));
            return dedupe(sorted.map(a => a.entry));
        }

        const terms = q.toLowerCase().split(/\s+/).filter(Boolean);
        if (!terms.length)
            return [];

        const scored = [];
        for (const item of activeList) {
            if (!item || !item.entry)
                continue;
            if (terminalOnly && !item.entry.runInTerminal)
                continue;

            const score = scoreApp(item, terms, targetField);
            if (score > 0)
                scored.push({
                    score: score,
                    item: item
                });
        }

        // Sort by score descending; on tie, sort alphabetically A-Z
        scored.sort((a, b) => {
            if (b.score !== a.score)
                return b.score - a.score;
            return (a.item.name || "").localeCompare(b.item.name || "", undefined, { sensitivity: "base" });
        });

        return dedupe(scored.map(s => s.item.entry));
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
        return (item && item.name) ? item.name : "";
    }

    key: "name"
    keys: ["name"]
    weights: [1.0]

    list: appDb.apps
    useFuzzy: false

    AppDb {
        id: appDb

        path: `${Paths.state}/apps.sqlite`
        favouriteApps: GlobalConfig.launcher.favouriteApps
        entries: DesktopEntries.applications.values.filter(a => !Strings.testRegexList(GlobalConfig.launcher.hiddenApps, a.id))
    }
}
