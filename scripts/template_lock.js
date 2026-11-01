// Generate a package-lock.json for the template that locks every npm package
// except prettynice. We can't lock prettynice because the template ships in
// the prettynice npm package, so it would have to lock an older version.
//
//   node scripts/template_lock.js write   regenerate from package.json
//   node scripts/template_lock.js check   check it matches what `write` would output

const { execFileSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const template = path.join(__dirname, "..", "templates", "init");
const packagePath = path.join(template, "package.json");
const lockPath = path.join(template, "package-lock.json");

const readJson = (file) => JSON.parse(fs.readFileSync(file, "utf8"));

function write() {
    const pkg = readJson(packagePath);
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), "prettynice-lock-"));
    try {
        const withoutPrettynice = structuredClone(pkg);
        delete withoutPrettynice.dependencies.prettynice;
        fs.writeFileSync(
            path.join(dir, "package.json"),
            JSON.stringify(withoutPrettynice, null, 2),
        );
        execFileSync("npm", ["install", "--package-lock-only", "--ignore-scripts"], {
            cwd: dir,
            stdio: "inherit",
            // npm is npm.cmd there, which only starts through a shell.
            shell: process.platform === "win32",
        });
        const lock = readJson(path.join(dir, "package-lock.json"));
        // npm names the project after the temp directory.
        delete lock.name;
        delete lock.packages[""].name;
        lock.packages[""].dependencies = pkg.dependencies;
        fs.writeFileSync(lockPath, JSON.stringify(lock, null, 2) + "\n");
    } finally {
        fs.rmSync(dir, { recursive: true, force: true });
    }
}

function check() {
    const pkg = readJson(packagePath);
    const lock = readJson(lockPath);
    const root = lock.packages[""];
    const problems = [];
    const same = (a, b) => JSON.stringify(a ?? {}) === JSON.stringify(b ?? {});

    if (!same(root.dependencies, pkg.dependencies)) {
        problems.push("its dependencies don't match package.json's");
    }
    if (!same(root.devDependencies, pkg.devDependencies)) {
        problems.push("its devDependencies don't match package.json's");
    }
    for (const key of Object.keys(lock.packages)) {
        if (key === "node_modules/prettynice" || key.endsWith("/node_modules/prettynice")) {
            problems.push(`it locks prettynice (${key})`);
        }
    }

    if (problems.length > 0) {
        console.error(`${path.relative(process.cwd(), lockPath)} is out of date:`);
        for (const problem of problems) {
            console.error(`  - ${problem}`);
        }
        console.error("Run `just lock-template` to regenerate it.");
        process.exit(1);
    }
}

const commands = { write, check };
const command = commands[process.argv[2]];
if (!command) {
    console.error("Usage: node scripts/template_lock.js write|check");
    process.exit(1);
}
command();
