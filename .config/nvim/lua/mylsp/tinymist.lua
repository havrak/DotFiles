return {
    single_file_support = true,
    root_markers = { "main.typ", ".git" },
    flags = {
        debounce_text_changes = 2500,
    },
    settings = {
        exportPdf = "onSave",
        outputPath = "$dir/$name",
        formatterMode = "typstyle",
        semanticTokens = "disable",

        -- Report compilation status in the LSP. Note this is NOT what controls
        -- in-memory compilation on typing: `exportPdf` above and
        -- `preview.refresh` below are both "onSave", so nothing is compiled
        -- (or exported) until you save.
        compileStatus = "enable",

        -- Preview configuration
        preview = {
            -- Options: "onSave" or "never"
            refresh = "onSave",
            -- Prevent the preview server from watching in-memory edits
            invertColors = "never",
        },
    },
}
