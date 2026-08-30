#!/bin/zsh
# janitor-categories.zsh
# ---------------------------------------------------------------------------
# The ONLY file you need to edit to tune how files are sorted.
# It is sourced by the engine, so a mistake here cannot break the engine.
#
# Extensions are written WITHOUT the leading dot, in lowercase.
# Category names become folder names, so they must be legal folder names.
#
# Fills in:  JAN_MAP  JAN_BUNDLE  JAN_LIBRARY  JAN_SKIP_NAMES
#            JAN_SKIP_SUFFIXES  JAN_NEVER_EXT  JAN_RECORDS_CATEGORIES
#            JAN_LEGACY_FOLDERS  JAN_CATEGORY_NOTES
# ---------------------------------------------------------------------------

typeset -gA JAN_MAP            # extension -> category
typeset -gA JAN_BUNDLE         # extension -> 1 : a folder Finder shows as one
                               #                  file, and we MAY move it
typeset -gA JAN_LIBRARY        # extension -> 1 : a folder Finder shows as one
                               #                  file, and we NEVER move it
typeset -gA JAN_CATEGORY_NOTES

_jan_cat()     { local c=$1; shift; local e; for e in "$@"; do JAN_MAP[$e]=$c; done }
_jan_bundle()  { local e; for e in "$@"; do JAN_BUNDLE[$e]=1;  done }
_jan_library() { local e; for e in "$@"; do JAN_LIBRARY[$e]=1; done }

# =========================================================== Artwork & Design
_jan_cat 'Artwork & Design' \
  psd psb psdc pdd procreate clip lip kra krz sai sai2 reb \
  afphoto afdesign afpub xcf rif riff mdp pdn psp pspimage cpt tvpp \
  ora skb ai svg svgz eps ps cdr cdt cmx indd indl indt indb idml inx \
  fig sketch xd qxp qxd sla scd pub xar pxd pxm emf wmf odg \
  icns pict pct graffle linea vectornator

# ==================================================================== Photos
_jan_cat 'Photos' \
  jpg jpeg jpe jfif png apng gif webp avif jxl heic heif heics \
  bmp dib tif tiff ico cur tga jp2 j2k jpf jpx ppm pgm pbm pnm

# ================================================================ Camera Raw
_jan_cat 'Camera Raw' \
  cr2 cr3 crw nef nrw arw srf sr2 raf orf ori rw2 rwl raw dng pef \
  srw x3f 3fr fff iiq mos mrw erf dcr kdc k25 mef gpr \
  xmp aae thm pp3 dop on1 cos cot lrcat lrdata lrprev \
  cocatalogdb cosessiondb

# ================================================================== 3D & CAD
_jan_cat '3D & CAD' \
  blend blend1 blend2 blend3 ma mb max c4d ztl zpr zsc sbs sbsar spp spsm \
  hip hipnc hiplc bgeo lxo lxf lwo lws 3dm skp zprj zpac tbscene tbmat \
  unitypackage prefab unity uasset umap uproject upk \
  obj mtl fbx dae stl ply 3ds glb gltf usd usda usdc usdz abc x3d wrl vox bvh \
  exr hdr dds ktx ktx2 \
  step stp iges igs dwg dxf dwf dwfx 3mf amf f3d rvt rfa rte \
  sldprt sldasm slddrw ipt iam idw catpart catproduct prt asm x_t x_b sat \
  gcode nc cnc dst emb plt

# ===================================================================== Video
# NOTE: "ts" is mapped to Video (MPEG transport stream), which is what the
# Windows original does. If you write TypeScript, move ts down into Code.
_jan_cat 'Video' \
  mp4 m4v mkv avi mov wmv flv f4v webm mpg mpeg m2v mpv mts m2ts ts vob \
  3gp 3g2 ogv rm rmvb asf divx qt dv mxf \
  srt vtt ass ssa sub idx \
  braw r3d ari cine \
  aep aepx aet prproj prel ppj drp drt drfx fcpxml fcpbundle fcpevent \
  fcpproject motn avp avb veg dvdproj theater \
  camproj tscproj trec nk nknc comp tnz xstage fla xfl swf spine \
  cmo3 can3 moc3

# ============================================================= Music & Audio
# NOTE: on a Mac "vst" is an audio plug-in, not a Visio template, so it is
# filed here rather than in Documents the way the Windows version has it.
_jan_cat 'Music & Audio' \
  mp3 wav flac aac ogg oga m4a m4b m4r wma opus aiff aif aifc alac ape wv \
  mka amr au caf dsf dff sd2 mid midi m3u m3u8 pls \
  als alp adg adv agr ams amxd asd alc ask flp fst fsc \
  logicx logic band rpp rpl rfxchain reapeaks ptx pts ptf ptt \
  cpr npr song bwproject bwpreset bwclip reason rns rps cwp cwb \
  aup aup3 xrns xrni \
  sf2 sfz nki nkm nkx nkc nks exs rex rx2 fxp fxb vstpreset aupreset \
  h2p nmsv vital vst vst3 component \
  mscz mscx sib mus musx musicxml mxl gp gp3 gp4 gp5 gpx gp7

# ===================================================================== Fonts
_jan_cat 'Fonts' \
  ttf otf ttc otc woff woff2 eot pfb pfa pfm afm fon fnt dfont bdf pcf \
  sfd glyphs glyphspackage vfb vfc vfj designspace fea ttx

# ========================================================= Brushes & Presets
# NOTE: "bundle" is deliberately NOT here. On a Mac a .bundle is a folder of
# executable code, so it lives in the never-move list further down instead.
_jan_cat 'Brushes & Presets' \
  abr tpl pat grd asl aco ase acb acv csh atn 8bf \
  brushset brush swatches sut kpp myb gbr gih vbr gpl \
  afbrushes afmacros afstyles afpalette aftemplate lrtemplate dcp costyle \
  icc icm cube 3dl look lut clr soc

# ================================================================= Documents
_jan_cat 'Documents' \
  pdf doc docx docm dot dotx dotm odt ott fodt rtf rtfd txt md markdown \
  epub mobi azw azw3 djvu fb2 tex bib pages wpd wps xps oxps chm \
  cbz cbr cb7 cbt one onepkg onetoc2 \
  vsd vsdx vsdm vss vsx vstx mpp mpx \
  html htm webarchive textclipping scriv \
  ppt pptx pptm pps ppsx ppsm pot potx potm odp otp key kth \
  msg eml emlx mbox mbx pst olm nsf oft \
  ics ical ifb vcs vcf vcard \
  p7m p7s asice sce bdoc edoc ddoc xsig asc sig

# ============================================================== Spreadsheets
_jan_cat 'Spreadsheets' \
  xls xlsx xlsm xlsb xlt xltx xltm ods ots fods csv tsv numbers \
  dif slk prn dbf

# ================================================================ Accounting
_jan_cat 'Accounting' \
  ofx qfx qbo qif qbx qby qbw qbb qbm qba qbr nd tlg iif \
  qdf qdfx qel qph ptb saj myo myox gnucash gcm mny mbf moneydance \
  mt940 sta camt aba pain 900 tsf tcp tax

# ============================================================== Certificates
_jan_cat 'Certificates' \
  pfx p12 cer crt der pem csr jks keystore p7b spc p8 mobileconfig

# =========================================================== Zips & Archives
_jan_cat 'Zips & Archives' \
  zip zipx rar 7z tar gz tgz bz2 tbz2 xz txz zst lz lzma lz4 \
  cab arj ace z lzh iso sit sitx hqx sparseimage sparsebundle

# ========================================================= Apps & Installers
_jan_cat 'Apps & Installers' \
  app exe msi msix msixbundle appx appxbundle msu msp apk aab ipa xip \
  dmg pkg mpkg deb rpm appimage prefpane saver qlgenerator

# ====================================================================== Code
_jan_cat 'Code' \
  ps1 psm1 psd1 bat cmd sh zsh bash fish command \
  py ipynb js jsx tsx java c cpp h m mm cs go rs rb php swift kt dart lua pl r \
  sql css vbs vba yaml yml json xml toml \
  scpt scptd applescript workflow playground xcodeproj xcworkspace plist

# ---------------------------------------------------------------------------
# PACKAGES: folders that Finder shows to you as a single file
# ---------------------------------------------------------------------------
# These ARE moved, because to you they are files. The category comes from
# JAN_MAP above, exactly like a real file.
_jan_bundle \
  app mpkg prefpane saver qlgenerator \
  rtfd scriv glyphspackage textclipping \
  logicx band fcpbundle fcpevent fcpproject dvdproj theater \
  vst vst3 component \
  scptd workflow playground xcodeproj xcworkspace \
  sparsebundle \
  pages numbers key

# These are NEVER moved. They are somebody's whole photo, music or video
# library, or a folder of executable code, and both are things an app holds
# open and remembers the path of.
#
# "download" is here too: a half-finished Safari download is a folder, and
# listing it here is what stops the old-files report reaching inside it.
# The .download suffix above is what actually leaves it alone.
_jan_library \
  photoslibrary migratedphotolibrary aplibrary lrlibrary \
  musiclibrary tvlibrary imovielibrary itlp \
  framework bundle kext plugin appex xpc dsym xcappdata \
  trash noindex lproj download

# ---------------------------------------------------------------------------
# Files that are NEVER moved, matched by exact name (case-insensitive)
# ---------------------------------------------------------------------------
typeset -ga JAN_SKIP_NAMES
JAN_SKIP_NAMES=(
  '.ds_store' '.localized' '.dropbox' '.dropbox.attr'
  '.com.apple.timemachine.donotpresent' '.fseventsd' '.spotlight-v100'
  '.trashes' '.documentrevisions-v100' '.temporaryitems' '.apdisk'
  'desktop.ini' 'thumbs.db'
  '_what-is-this.txt' 'where are my files.html'
)

# ---------------------------------------------------------------------------
# NEVER moved, matched by how the NAME ENDS (not the extension)
# ---------------------------------------------------------------------------
# Partial downloads: "movie.mkv.!qB" has extension "!qb" but "big.iso.aria2"
# would otherwise be classified as an unknown extension. Suffix matching
# catches both forms. Safari uses a ".download" folder, which is handled by
# the never-move package list above.
typeset -ga JAN_SKIP_SUFFIXES
JAN_SKIP_SUFFIXES=(
  '.crdownload' '.part' '.partial' '.tmp' '.opdownload' '.download'
  '.!qb' '.!ut' '.!bt' '.aria2' '.bc!' '.filepart' '.dctmp'
  '.crswap' '.td' '.temp' '.tmp~' '.pending'
)

# ---------------------------------------------------------------------------
# NEVER moved, matched by extension
# ---------------------------------------------------------------------------
# webloc/inetloc/ftploc/url : someone deliberately put that pointer there.
# icloud                    : an iCloud placeholder for a file that is not
#                             actually on this Mac. Moving it would drag the
#                             real file down out of the cloud.
# savedsearch               : the flat "see everything" views this tool makes.
typeset -ga JAN_NEVER_EXT
JAN_NEVER_EXT=( 'webloc' 'inetloc' 'ftploc' 'url' 'icloud' 'savedsearch' )

# ---------------------------------------------------------------------------
# Categories exempt from the "old files" report
# ---------------------------------------------------------------------------
# An archived contract is doing its job. An installer nobody ran in two years
# is clutter. Only the clutter categories get reported.
typeset -ga JAN_RECORDS_CATEGORIES
JAN_RECORDS_CATEGORIES=(
  'Documents' 'Spreadsheets' 'Accounting' 'Certificates' '3D & CAD'
)

# ---------------------------------------------------------------------------
# Folder names from older versions of this tool
# ---------------------------------------------------------------------------
# NEVER remove a line here. These are recognised as ours so that a folder made
# by an older version is not reported to the user as junk they could delete.
typeset -ga JAN_LEGACY_FOLDERS
JAN_LEGACY_FOLDERS=(
  'Images' 'Audio' 'Presentations' 'Archives' 'Installers'
  'Data' 'Torrents' 'Shortcuts' 'Other' 'Everything Else'
)

# ---------------------------------------------------------------------------
# The short note dropped into folders whose name is not self-explanatory
# ---------------------------------------------------------------------------
JAN_CATEGORY_NOTES=(
  'Camera Raw'        'Photos straight out of a camera (RAW files), plus the small settings files that record your edits. Keep each pair together.'
  'Brushes & Presets' 'Brushes, swatches, filters, LUTs and other add-ons for creative apps.'
  'Accounting'        'Files that only your accounting software can open - bank exports, ledgers, backups.'
  'Certificates'      'Security certificates and keys. Treat these as private and do not share them.'
  'Everything Else'   'Files whose type this tool did not recognise. Nothing is wrong with them.'
)

unfunction _jan_cat _jan_bundle _jan_library
return 0
