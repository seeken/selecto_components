defmodule SelectoComponents.SafeURLTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias SelectoComponents.Modal.IframeModal
  alias SelectoComponents.SafeURL
  alias SelectoComponents.Views.Detail.RowActions

  @unsafe [
    "java\tscript:alert(1)",
    "java\nscript:alert(1)",
    "java\rscript:alert(1)",
    "\x01javascript:alert(1)",
    "javascript:alert(1)",
    "JavaScript:alert(1)",
    "data:text/html,x",
    "vbscript:x",
    "//evil.example",
    "/\\evil.example",
    "\\\\evil.example",
    "/\t/evil.example",
    "https://ok.example/\x7F",
    "https://ok.example/a b",
    "/a\0b",
    "javascript:{alert(1)}",
    "//evil.example/{x}",
    <<"/", 255>>,
    "",
    nil,
    :javascript
  ]

  test "refuses URLs a browser would read as a script or another host" do
    for url <- @unsafe do
      assert SafeURL.sanitize(url) == nil, inspect(url)
      assert RowActions.sanitize_url(url) == nil, inspect(url)
    end
  end

  test "keeps web and same-origin URLs" do
    for url <- [
          "https://ok.example/a?b=c#d",
          "HTTP://ok.example",
          "/orders/42?tab=a&next=b",
          "orders/42",
          "?page=2",
          "#top",
          "/orders/{id}",
          "https://ok.example/a|b"
        ] do
      assert SafeURL.sanitize(url) == url
    end

    assert SafeURL.sanitize("  /orders  ") == "/orders"
  end

  test "the iframe modal never renders an unsafe source" do
    for {url, shown?} <- [{"https://ok.example/embed", true}, {"java\tscript:alert(1)", false}] do
      html = render_component(IframeModal, id: "modal", title: "Row", iframe_url: url)
      assert html =~ "<iframe" == shown?
      refute html =~ "script:alert"
    end
  end
end
