defmodule SelectoComponents.SafeURL do
  @moduledoc """
  Accepts the URLs that row data may put in a link or an iframe.

  Only `http`, `https` and same-origin relative URLs pass. Browsers drop tabs
  and newlines inside a URL and read a backslash as a slash, so
  `java\\tscript:` and `/\\host` are refused before the scheme is read.
  """

  @unsafe_characters ~r/[\x00-\x20\x7F\\]/

  @spec sanitize(term()) :: String.t() | nil
  def sanitize(url) when is_binary(url) do
    trimmed = String.trim(url)

    if trimmed == "" or not String.valid?(trimmed) or trimmed =~ @unsafe_characters do
      nil
    else
      sanitize_scheme(trimmed)
    end
  end

  def sanitize(_url), do: nil

  defp sanitize_scheme(url) do
    case URI.new(url) do
      {:ok, %URI{scheme: scheme}} when scheme in ["http", "https"] -> url
      {:ok, %URI{scheme: nil, host: nil}} -> if relative?(url), do: url
      {:ok, _other_scheme} -> nil
      {:error, _part} -> sanitize_loose(url)
    end
  end

  # Templates can put characters in a URL that `URI.new/1` refuses and browsers
  # accept (`{`, `|`, letters outside ASCII). Such a URL has to begin like an
  # allowed one.
  defp sanitize_loose(url) do
    cond do
      url =~ ~r/\Ahttps?:\/\//i -> url
      url =~ ~r/\A[\/?#]/ and relative?(url) -> url
      true -> nil
    end
  end

  defp relative?(url), do: not String.starts_with?(url, "//")
end
