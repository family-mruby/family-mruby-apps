# AREA512 tour: a walk through the AREA512 Ruby API, one scene per part,
# run on the AREA512 compatibility layer of area512_runner. Its own files
# (state.rb ... main.rb, in the order of main.manifest) use the AREA512 API
# only, so the same files run on AREA512 itself.
require "/app/usr/area512_runner/area512"

class Area512Tour < Area512App
end
