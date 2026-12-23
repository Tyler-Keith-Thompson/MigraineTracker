"""The Info.plist keys that tell the app where its remote logging goes, from `--define` values.

`--define=axiom_ingest_token=<token>` puts the Axiom API token in the plist under
`HeadfrontAxiomIngestToken`; without it, or with it empty, the key is left out and the app sends
nothing. `--define=axiom_dataset=<name>` names the dataset under `HeadfrontAxiomDataset`,
`headfront-logs` by default. `just phone-install` and `just phone-install-release` pass the token from
the Keychain (tools/iphone/axiom-flags.sh), so it is never in the repository.

The fragment is written by `ctx.actions.write`, so the token is no action's command line.
"""

def _plist_string(value):
    return value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")

def _remote_logging_infoplist_impl(ctx):
    token = ctx.var.get("axiom_ingest_token", "").strip()
    dataset = ctx.var.get("axiom_dataset", "headfront-logs").strip() or "headfront-logs"
    entries = ["\t<key>HeadfrontAxiomDataset</key>\n\t<string>%s</string>\n" % _plist_string(dataset)]
    if token:
        entries.append("\t<key>HeadfrontAxiomIngestToken</key>\n\t<string>%s</string>\n" % _plist_string(token))
    plist = ctx.actions.declare_file(ctx.label.name + ".plist")
    ctx.actions.write(
        output = plist,
        content = "".join([
            '<?xml version="1.0" encoding="UTF-8"?>\n',
            '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n',
            '<plist version="1.0">\n<dict>\n',
        ] + entries + ["</dict>\n</plist>\n"]),
    )
    return [DefaultInfo(files = depset([plist]))]

remote_logging_infoplist = rule(
    implementation = _remote_logging_infoplist_impl,
    doc = "An Info.plist fragment naming the Axiom dataset and, when one is defined, the token.",
)
