#!/usr/bin/perl
# Loads libLappetMedia.dylib into the system perl and starts the Now Playing stream.
# Usage: /usr/bin/perl lappet-media.pl /path/to/libLappetMedia.dylib
#
# Why perl: the private MediaRemote framework only answers Apple-signed processes, and
# /usr/bin/perl is one. Loading a library through DynaLoader this way is the technique of
# mediaremote-adapter (https://github.com/ungive/mediaremote-adapter, BSD 3-Clause,
# Copyright (c) 2025 Jonas van den Berg and contributors). See THIRD_PARTY_NOTICES.md.
use strict;
use warnings;
use DynaLoader;

my $lib = shift @ARGV or die "usage: lappet-media.pl <libLappetMedia.dylib>\n";
my $handle = DynaLoader::dl_load_file($lib, 0)
    or die "lappet: cannot load $lib: " . (DynaLoader::dl_error() // '') . "\n";
my $symbol = DynaLoader::dl_find_symbol($handle, "lappet_media_stream")
    or die "lappet: symbol missing: " . (DynaLoader::dl_error() // '') . "\n";
DynaLoader::dl_install_xsub("main::lappet_media_stream", $symbol);
lappet_media_stream();
