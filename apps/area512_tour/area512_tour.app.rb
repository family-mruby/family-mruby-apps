# AREA512 tour: a walk through the AREA512 Ruby API, one scene per part,
# run on the AREA512 compatibility layer of area512_runner. Its own files
# (state.rb ... main.rb, in the order of main.manifest) use the AREA512 API
# only, so the same files run on AREA512 itself.
begin
  # where area512_runner is (FmrbApp.app_dir_of; firmware before it has none: /app/usr)
  require ((FmrbApp.respond_to?(:app_dir_of) && FmrbApp.app_dir_of("area512_runner")) || "/app/usr/area512_runner") + "/area512"
rescue LoadError
  raise "Needs AREA512 Launcher (area512_runner). Install it from App Store."
end

class Area512Tour < Area512App
end
