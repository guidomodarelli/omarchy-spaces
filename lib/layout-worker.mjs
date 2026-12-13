// Computes the two Mission Control layouts (lib/layout.mjs) off the main
// thread, for AsyncLayout.qml: with many windows each layout takes tens of
// milliseconds in Qt's JavaScript engine, and there it would freeze the view.
import * as Layout from "layout.mjs"

WorkerScript.onMessage = function (request) {
  WorkerScript.sendMessage({
    token: request.token,
    small: Layout.exposeLayout(request.sizes, request.smallSpace),
    enlarged: Layout.exposeLayout(request.sizes, request.enlargedSpace)
  })
}
