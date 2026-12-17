# A saved address can still be offline

The chat command `/connect` lets you save a local vLLM address while model access is off. The dialog checks the address. The app checks permission again when it has a request to send.

## Try the rule without a server

Run the [offline check](../tools/check-endpoints.sh) from the repository root on macOS with Swift 6.2 or newer. Leave `STUDY_LOCAL_MODELS` unset. The [test cases](../tools/CheckEndpoints.swift#L5-L29) pass the enabled flag directly, so both branches run without opening a connection.

```sh
tools/check-endpoints.sh
```

The first two lines use exactly the same address.

```text
PASS models off  http://127.0.0.1:11434 → deny
PASS models on  http://127.0.0.1:11434 → allow
```

Later, `http://localhost.example.invalid:11434` returns `deny` even with access on. [`permits`](../Salehman%20AI/App/PublicAccess.swift#L14-L21) checks the whole host. It also checks the scheme, port and URL components. An `allow` tells you that the URL passed those checks. It tells you nothing about which process, if any, is listening.

## Follow one vLLM request

1. **Save the address.** The [chat dialog](../Salehman%20AI/Views/ContentView.swift#L144-L162) uses [`normalizedServerURL`](../Salehman%20AI/Views/ContentView.swift#L807-L815) to turn `127.0.0.1:8000` into `http://127.0.0.1:8000/v1`. Saving also selects vLLM and sets the model name to `salehman`. The dialog leaves the server untested.
2. **Build the request.** [vLLM](../Salehman%20AI/LLM/VLLM.swift#L29-L49) reads the stored endpoint and model. The [chat client](../Salehman%20AI/LLM/OpenAICompatibleClient.swift#L208-L212) appends `/chat/completions`. Both [regular](../Salehman%20AI/LLM/OpenAICompatibleClient.swift#L44-L60) and [streaming](../Salehman%20AI/LLM/OpenAICompatibleClient.swift#L76-L92) requests pass through `PublicAccess.local`.
3. **Check permission.** [`check`](../Salehman%20AI/App/PublicAccess.swift#L40-L65) requires the local transport, [the launch setting](../Salehman%20AI/App/PublicAccess.swift#L5-L12) and an allowed URL. A denial throws `URLError(.notConnectedToInternet)` before the session sends anything. For an allowed request the app sets the host to `127.0.0.1`. The [session delegate](../Salehman%20AI/App/PublicAccess.swift#L23-L38) refuses redirects.

## If saving works but chat does not

Check [Settings → Study edition](../Salehman%20AI/Views/SettingsView.swift#L59-L66) first. If you intended to stay offline, a denial is expected. To use your own trusted server, follow the [launch instructions](../README.md#try-a-local-model). Check the [endpoint and model name](../Salehman%20AI/Views/SettingsView.swift#L719-L750) after using `/connect`. The server may use a different model name. Enter the base URL ending in `/v1` for this example. The client adds the rest.

In Xcode, [`ConnectURLTests`](../Salehman%20AITests/ChatTranscriptLogicTests.swift#L198-L223) covers the dialog's URL handling. [`disabledTransportRejectsLocalTraffic`](../Salehman%20AITests/StudyEditionTests.swift#L20-L30) checks the error from the disabled transport. The shell check covers the URL rule alone.
