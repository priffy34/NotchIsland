use strict;
use warnings;
use DynaLoader;
my $lib = DynaLoader::dl_load_file($ARGV[0],0) or die DynaLoader::dl_error();
my $entry = DynaLoader::dl_find_symbol($lib,"island_main") or die DynaLoader::dl_error();
DynaLoader::dl_install_xsub("main::start",$entry);
&start();
