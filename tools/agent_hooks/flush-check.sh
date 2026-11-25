#!/usr/bin/env bash
# The flush rules of UI.md 12 (Atlas-Taskbar is the reference), read from the sources.
#
#   flush-check.sh [REPO]       -> findings on stdout (ui-check.sh calls this)
#
# Exit: 0 nothing to report | 1 findings printed | 2 the repo has no UI sources
#
#   heading           what it found                                          UI.md 12
#   ----------------  -----------------------------------------------------  --------
#   WRAPPER PADDING   a wrapper (wrap, rail, menu, panel, column) that has   1
#                     padding of its own
#   FADING BORDER     border-image: an edge drawn with a picture/gradient    1
#   CORNERS           one thing with one radius at rest and another in a     2
#                     state (hover, focus, active)
#   GLYPH CELL        a glyph (owlkettle Icon) outside the one glyph cell    3
#   SAME NAME TWICE   a tab or chip name repeated as a heading               5
#   LABEL ABOVE FIELD a label placed above its field                         6
#   FIELD GRADIENT    a field with a gradient background                     7
#   HANDLE            a resize handle under 8 px, or a Paned with no rule    9
#   SCROLLBAR         scrollbars that are always on, or no overlay setting   10
#   BUSY SHIFT        a line that appears and disappears while work runs     11
#
# A place that is right for a reason says so on its line or the line above:
#   # otter: glyph cell <why>      (GLYPH CELL)
exec perl -x -- "$0" "$@"
#!perl
use strict;
use warnings;

my $root = shift // '.';
chdir $root or exit 2;
my @all = split /\n/, `git ls-files 2>/dev/null`;
my $skip = qr{nimcache|/build/|/build\.|node_modules|/submodules/|_backup/|\.stale|/ref[0-9]|\.min\.};
@all = grep { !/$skip/ && -f $_ } @all;
my @css = grep { /\.css$/ } @all;
my @src = grep { m{\.(nim|js|html)$} && m{(client|gtk|webui|owl|/ui|menu|panel|assets|widgets)}i
                 && !m{(^|/)(evaluation|tests?)/} } @all;
exit 2 unless @css || @src;

my %found;
my @order = ('WRAPPER PADDING', 'FADING BORDER', 'CORNERS', 'GLYPH CELL', 'SAME NAME TWICE',
             'LABEL ABOVE FIELD', 'FIELD GRADIENT', 'HANDLE', 'SCROLLBAR', 'BUSY SHIFT');
my %say = (
  'WRAPPER PADDING' => 'a wrapper has padding of its own. Wrappers hold their rows flush: no padding, no gaps, the wrapper clips (UI.md 12.1).',
  'FADING BORDER'   => 'an edge drawn with border-image. Wrappers carry no edge decoration (UI.md 12.1).',
  'CORNERS'         => 'one thing has one radius at rest and another when hovered, focused or active. The state box has the thing\'s own corners (UI.md 12.2).',
  'GLYPH CELL'      => 'a glyph is placed outside the glyph cell. Every list keeps a fixed glyph column, so glyphs of rows above each other line up (UI.md 12.3).',
  'SAME NAME TWICE' => 'a tab or chip name is repeated as a heading. Say a name once (UI.md 12.5).',
  'LABEL ABOVE FIELD' => 'a label sits above its field. The label sits in the field\'s top border (UI.md 12.6).',
  'FIELD GRADIENT'  => 'a field has a gradient background. Fields are solid (UI.md 12.7).',
  'HANDLE'          => 'a resize handle is under 8 px, or a Paned has no handle rule. Handles are at least 8 px wide with a visible line (UI.md 12.9).',
  'SCROLLBAR'       => 'scrollbars are always on or the overlay setting is missing. Thin, hidden at rest, never over content (UI.md 12.10).',
  'BUSY SHIFT'      => 'a line appears and disappears while work runs, so the layout jumps on every press. Show work in a fixed slot (UI.md 12.11).',
);
sub add { my ($h, $place) = @_; push @{ $found{$h} }, $place; }
sub slurp { my $f = shift; open my $fh, '<', $f or return ''; local $/; my $t = <$fh>; close $fh; return $t; }

# ---------------------------------------------------------------- style sheets
my $handleRule = 0;
for my $f (@css) {
  my $t = slurp($f);
  $t =~ s{/\*.*?\*/}{}gs;
  my %radius;
  while ($t =~ /([^{}]+)\{([^{}]*)\}/g) {
    my ($sel, $body) = ($1, $2);
    $sel =~ s/\s+/ /g; $sel =~ s/^ | $//g;
    my ($last) = $sel =~ /([^\s>]+)\s*$/;
    $last //= $sel;
    add('FIELD GRADIENT', "$f  $sel")
      if $sel =~ /(?:\b(?:entry|input|textarea|spinbutton|select)\b|[-._]field)/i && $body =~ /gradient/i;
    add('FADING BORDER', "$f  $sel") if $body =~ /(?:^|[;\s])border-image\s*:/;
    if ($sel =~ /paned\s*>\s*separator|[-._](?:handle|grip|resizer|splitter)\b/i) {
      my $w;
      for my $k ('min-width', 'min-height', 'width', 'height') {
        if ($body =~ /(?:^|[;\s])\Q$k\E\s*:\s*(\d+)px/) { $w = $1 if !defined $w || $1 > $w; }
      }
      if (defined $w) { $handleRule = 1 if $w >= 8; add('HANDLE', "$f  $sel  ($w px)") if $w < 8; }
    }
    if ($last =~ /[-._](?:wrap|wrapper|rail|menu|panel|column|drawer)(?:$|[-:.])/i
        && $last !~ /(?:button|label|entry|row|item|title|head|section|legend|field)/i
        && $body =~ /(?:^|[;\s])padding(?:-[a-z]+)?\s*:\s*([^;]+)/ && $1 =~ /[1-9\$]/) {
      add('WRAPPER PADDING', "$f  $sel");
    }
    next unless $body =~ /(?:^|[;\s])border-radius\s*:\s*([^;]+)/;
    my $r = $1; $r =~ s/\s+/ /g; $r =~ s/\s+$//;
    for my $one (split /,/, $sel) {
      $one =~ s/^\s+|\s+$//g;
      (my $b = $one) =~ s/:(?:hover|focus|focus-visible|active|checked|selected)//g;
      $b =~ s/\.(?:forge-on|active|on|selected|ak-on|mw-on|is-active|ak-row-active)\b//g;
      push @{ $radius{$b} }, [$one, $r];
    }
  }
  for my $b (sort keys %radius) {
    my %seen = map { $_->[1] => 1 } @{ $radius{$b} };
    add('CORNERS', "$f  $b  (" . join(' vs ', sort keys %seen) . ')') if keys %seen > 1;
  }
  add('SCROLLBAR', "$f  overflow: scroll shows a bar even when nothing scrolls") if $t =~ /overflow(?:-[xy])?\s*:\s*scroll/;
}

# --------------------------------------------------------------------- sources
my ($usesPaned, $usesScrolled, $overlaySet) = ('', '', 0);
for my $f (grep { /\.nim$/ } @all) { $overlaySet = 1 if slurp($f) =~ /gtk-overlay-scrolling/; }
$overlaySet = 1 if grep { slurp($_) =~ /gtk-overlay-scrolling/ } grep { /\.(css|nims)$/ } @all;
for my $f (@src) {
  my $t = slurp($f);
  my @L = split /\n/, $t, -1;
  my $proc = '';
  my (%tabs, %heads);
  if ($f =~ /\.nim$/) {
    $usesPaned ||= $f if $t =~ /^\s*Paned\b/m;
    $usesScrolled ||= $f if $t =~ /^\s*ScrolledWindow\b/m;
    for my $lit ($t =~ /tabStrip\(\s*@?\[([^\]]*)\]/g) { $tabs{lc $_} = 1 for $lit =~ /"([^"]+)"/g; }
    $tabs{lc $_} = 1 for $t =~ /akChip\(\s*"([^"]+)"/g;
    $heads{lc $_} = 1 for $t =~ /(?:heading|groupHead|sectionTitle)\(\s*"([^"]+)"/g;
    for my $n (sort keys %tabs) { add('SAME NAME TWICE', "$f  \"$n\"") if $heads{$n}; }
  }
  for my $i (0 .. $#L) {
    my $l = $L[$i];
    my $prev = $i ? $L[$i - 1] : '';
    $proc = $1 if $l =~ /^(?:proc|method|template|func)\s+([A-Za-z0-9_]+)/;
    if ($f =~ /\.nim$/) {
      add('GLYPH CELL', "$f:" . ($i + 1) . "  in $proc")
        if $l =~ /^\s*Icon\b/ && $proc ne 'glyphCell' && $l !~ /otter: glyph cell/ && $prev !~ /otter: glyph cell/;
      if ($l =~ /^(\s*)(?:Entry|DropDown|ColorButton|SpinButton)\b/) {
        my $ind = length $1; my $seen = 0;
        for (my $k = $i - 1; $k >= 0 && $seen < 3; $k--) {
          next if $L[$k] =~ /^\s*$/;
          $seen++;
          $L[$k] =~ /^(\s*)/; my $kind = length $1;
          last if $kind < $ind;
          if ($kind == $ind && $L[$k] =~ /^\s*(?:insert\(line\(|Label\b|insert\(heading)/) {
            add('LABEL ABOVE FIELD', "$f:" . ($i + 1)); last;
          }
        }
      }
      if ($l =~ /^\s*if\b.*\b(?:busy|loading|working|pending|progress)\b.*:\s*$/) {
        for my $k ($i + 1 .. ($i + 3 > $#L ? $#L : $i + 3)) {
          if ($L[$k] =~ /^\s*(?:insert\(line\(|Label\b)/) { add('BUSY SHIFT', "$f:" . ($i + 1)); last; }
        }
      }
    } else {
      if ($l =~ /<label\b/ && $l !~ /class="[^"]*(?:legend|float|inline|sr-only)/) {
        for my $k ($i .. ($i + 2 > $#L ? $#L : $i + 2)) {
          if ($L[$k] =~ /<(?:input|select|textarea)\b/) { add('LABEL ABOVE FIELD', "$f:" . ($i + 1)); last; }
        }
      }
    }
  }
}
add('HANDLE', "$usesPaned  a Paned is used but no `paned > separator` rule makes the handle 8 px or more")
  if $usesPaned && !$handleRule;
add('SCROLLBAR', "$usesScrolled  ScrolledWindow is used and the `gtk-overlay-scrolling` setting is never set")
  if $usesScrolled && !$overlaySet;

# ---------------------------------------------------------------------- output
my $any = 0;
for my $h (@order) {
  next unless $found{$h};
  my @p = @{ $found{$h} };
  $any = 1;
  print "$h — $say{$h}\n";
  print "  $_\n" for map { length > 150 ? substr($_, 0, 150) : $_ } @p[0 .. ($#p > 3 ? 3 : $#p)];
  print "  (+" . (@p - 4) . " more)\n" if @p > 4;
}
exit($any ? 1 : 0);
