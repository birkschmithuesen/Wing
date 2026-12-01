# MCP connector setup and sign-in

Open **Hermes administration → Access and connectors → MCP connectors** for the selected connection and profile.

The switch beside a connector saves its enabled state and reloads that
profile’s MCP tools. The switch becomes available again after the reload and
readback. To force an existing connection to rebuild its tools, turn the
connector off, wait for the switch to become available, then turn it back on.

## Add a connector

Remote services support browser sign-in, bearer tokens, no authentication or custom headers. Programs running on Hermes accept a command, one argument per line and optional environment credentials. Fields explain their format; custom-header values are sent exactly as entered, while bearer-token setup adds the authentication prefix.

Advanced settings support pre-registered OAuth clients, authentication methods, scopes, registered callbacks and certificate/key/CA paths on the server. The form does not upload certificates, install programs, import arbitrary configuration or convert an existing connector's authentication mode.

Creating a connector saves its configuration. **Test connection** connects to the service or starts the configured program. Browser authentication proceeds to sign-in.

The open form keeps its draft, including entered credentials, while you edit. Leaving or changing profiles asks for discard confirmation. Draft credentials are not saved on the phone. If setup is unconfirmed, review the connector list before retrying: some credentials may already have been saved on Hermes.

## Browser sign-in

Start sign-in opens the service's browser authorization page. Wing can receive a supported callback on the phone, or you can paste the full callback URL into the sign-in screen. A received callback is not success until Hermes confirms authorization.

A configured callback remains authoritative. If the phone's callback port is occupied, resolve the displayed error before retrying. Providers can reject callback addresses or client registration. Tokens and renewal are managed by Hermes.

Cancel closes the sign-in flow. If Hermes lacks the required sign-in support, Wing provides update guidance without upgrading the server automatically. Device-code and other unsupported remote sign-in methods provide instructions to complete login on the same server and profile.

After external login, return to **Test connection**. Use **Reconnect MCP tools** below the list to apply configuration and sign-ins to existing chats. Its confirmation explains that it affects all server profiles and may increase token usage on the next message.

## Choose tools for a profile

In **MCP connectors**, open a connector and choose **Tool access** to see its tools.
Plugin-managed connectors open a read-only list.
**All tools** also allows future tools the connector exposes. **Selected tools**
lets you search the list and choose which tools the profile can use. An empty
selection allows zero server-native tools. If the connector changes while you're
editing, Wing keeps your selection so you can review its latest settings.

Use **Reconnect MCP tools** to apply the saved selection to existing chats.

## Cached runtime status

Connector rows and details also show Hermes' last runtime observation, including
connection and authentication status. Refresh reads this cache without starting
a connector or testing it. **Sign in again** identifies a reported authentication
problem. Cached status and an explicit test have separate check times and results;
a failed refresh keeps the last known observation labelled as such.

## Connected apps

Hosted app accounts have a separate destination at **Administration → Access and
connectors → Connected apps**, when supported by your Hermes setup. Add a named
account, open its authorization link, then use **Check authorization** to confirm
it. Accounts for the same app can be named, reconnected or removed separately.

A chat can ask you to sign in, enable a disabled MCP server or install a
connector. Use the browser icon for sign-in, the power icon for Enable or the
download icon for Install. Review the command or address shown in the card and
enter any credentials requested by Hermes. Return from browser sign-in to see
Hermes' result or open **More connection actions** to check status or skip a
target. **Retry** appears on a failed or expired target. The **Close connection
request** icon (×) closes the card and returns the results so far to Hermes.
For directory requests, **Browse apps** opens Connected apps with suggestions first.

## Check the result

A connector starts untested, shows progress while testing, then reports Connected or Connection failed. Open **Tool access** for tool names and descriptions. Expand **Failure details** for a failed test’s reported reason. A fresh test replaces the previous result.

A connection check establishes access at that time. See [Administration](ADMINISTRATION.md) for related profile settings and health checks.
