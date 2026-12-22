defmodule SelectoComponents.ExportedViewsIPAllowlistTest do
  use ExUnit.Case, async: true

  alias SelectoComponents.ExportedViews.IPAllowlist

  test "allows unrestricted exports when no allowlist is configured" do
    assert IPAllowlist.allowed?(%{}, {127, 0, 0, 1})
  end

  test "matches exact IPs and CIDR ranges" do
    view = %{ip_allowlist_text: "203.0.113.8\n10.0.0.0/24"}

    assert IPAllowlist.allowed?(view, {203, 0, 113, 8})
    assert IPAllowlist.allowed?(view, {10, 0, 0, 42})
    refute IPAllowlist.allowed?(view, {10, 0, 1, 42})
    refute IPAllowlist.allowed?(view, {127, 0, 0, 1})
  end

  test "only a blank allowlist is open" do
    for blank <- [nil, "", "  \n "] do
      assert IPAllowlist.allowed?(%{ip_allowlist_text: blank}, {127, 0, 0, 1})
      assert IPAllowlist.validate(blank) == :ok
    end

    for invalid <- ["not-an-ip", "10.0.0.0/99", "10.0.0.0/8x", "300.1.1.1", ",", "10", :any] do
      refute IPAllowlist.allowed?(%{ip_allowlist_text: invalid}, {127, 0, 0, 1})
      refute IPAllowlist.allowed?(%{ip_allowlist_text: invalid}, nil)
      assert {:error, {:invalid_ip_allowlist, [_ | _]}} = IPAllowlist.validate(invalid)
    end
  end

  test "an invalid entry matches nobody and is refused on save" do
    text = "10.0.0.1\ntypo"

    assert IPAllowlist.allowed?(%{ip_allowlist_text: text}, {10, 0, 0, 1})
    refute IPAllowlist.allowed?(%{ip_allowlist_text: text}, {10, 0, 0, 2})
    assert IPAllowlist.validate(text) == {:error, {:invalid_ip_allowlist, ["typo"]}}
    assert IPAllowlist.validate("10.0.0.1, 10.0.0.0/24, ::1") == :ok
  end
end
