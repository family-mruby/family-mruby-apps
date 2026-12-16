# frozen_string_literal: true

# The pre-store check's "version" in the browser version: no git in the
# VM. Opened on a PC (rake serve), the PC's helper reads the committed list
# as server.rb does (git show HEAD:registry.json); otherwise the list is
# fetched from where the store itself reads it (the published
# registry.json, FmrbWeb.config["registry"]). Not reached: nil, and the item
# says it is not in the list (a note), as before.
require_relative "../lib/prestore"

module RpgEditor
  module PrestoreInVm
    def registry
      return FmrbWeb.helper("registry")["registry"] if FmrbWeb.helper?

      url = FmrbWeb.config["registry"].to_s
      return nil if url.empty?

      r = FmrbWeb.host("fetch", { "url" => url }, timeout: 10)
      r["status"] == 200 ? JSON.parse(r["body"]) : nil
    rescue FmrbWeb::HostError, FmrbWeb::HelperError, JSON::ParserError
      nil
    end
  end

  Prestore.prepend(PrestoreInVm)
end
