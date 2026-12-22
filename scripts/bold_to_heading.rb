#!/usr/bin/env ruby
# frozen_string_literal: true

# 1行まるごと太字で、見出しの役割をしている行を見出しに変える（ADR-0024）。
#
# レベル: 直前の見出しの1つ下。前に見出しがなければ ##
# 末尾の「：」は落とす。前後に空行を入れる。
# 対象外: p.s.・追記・訂正など、レビュー記事の項目名（コメント:、評価: など）、SKIP_POSTS の記事、
#         LINKED_POSTS 以外のリンク付き太字（関連記事へのリンクが多いため）
#
# 安全策: 記号と空白を除いた本文が変わらないことをアサートする。
#
# Usage:
#   /opt/homebrew/opt/ruby/bin/ruby scripts/bold_to_heading.rb --dry-run
#   /opt/homebrew/opt/ruby/bin/ruby scripts/bold_to_heading.rb

require 'pathname'
require 'optparse'

Encoding.default_external = Encoding::UTF_8
$stdout.set_encoding('UTF-8')

POSTS_DIR      = Pathname.new(__dir__).parent / 'content' / 'posts'
FRONTMATTER_RE = /\A(---\n.*?\n---\n)(.*)\z/m

BOLD_LINE   = /\A\*\*([^*]+?)\*\*[：:]?[[:space:]]*\z/
LINKED_LINE = /\A(?:\[\*\*.+?\*\*\]\([^)]*\)|\*\*[^*]+\*\*|[[:space:]])+\z/
SKIP_TEXT   = /\A(?:p\.(?:p\.)?s|追記|訂正|Updated|コメント|評価|サムネイル画像|画像\(URL\))/i

SKIP_POSTS = [
  '200609/5fb1e1ed-f604-46f7-a00a-23f0980f7b14', # 同じ役割の行に太字でないものが混ざっている
  '200807/a06543ad',                             # 段落の本文ごと太字
  '202305/48e590c6',                             # 見出しではなく要点の強調
  '202507/1aced6fb'                              # 太字の後ろに本文が続く行と混ざっている
].freeze

LINKED_POSTS = %w[200905/ef4fd62a 201003/b39433b9].freeze

# 番号付きリストの1番目だけリスト記法になっている記事
LIST_HEADING = { '202502/bb08ae76' => /\A(1)\.\s+\*\*([^*]+)\*\*\s*\z/ }.freeze

def heading_text(line, key)
  if (m = line.match(BOLD_LINE))
    return nil if m[1].match?(SKIP_TEXT)

    return m[1].strip.sub(/[：:]\z/, '')
  end
  return line.gsub('**', '').strip if LINKED_POSTS.any? { |p| key.start_with?(p) } && line.include?('**') && line.match?(LINKED_LINE)

  _, re = LIST_HEADING.find { |p, _| key.start_with?(p) }
  m = re && line.match(re)
  m && "#{m[1]}\\. #{m[2].strip}"
end

def convert(body, key)
  out = []
  level = 1
  fence = false
  headings = []
  body.split("\n", -1).each do |line|
    fence = !fence if line.start_with?('```')
    level = Regexp.last_match(1).size if !fence && line =~ /\A(\#{1,6}) /
    text = fence ? nil : heading_text(line, key)
    if text
      heading = "#{'#' * (level + 1)} #{text}"
      headings << heading
      out << '' unless out.empty? || out.last.strip.empty?
      out << heading << :blank
    else
      out.pop if out.last == :blank && line.strip.empty?
      out[-1] = '' if out.last == :blank
      out << line
    end
  end
  out.pop if out.last == :blank
  [out.join("\n"), headings]
end

def skeleton(text)
  text.gsub(/[*#\\：:[:space:]]/, '')
end

dry_run = false
OptionParser.new do |opts|
  opts.banner = 'Usage: bold_to_heading.rb [--dry-run]'
  opts.on('--dry-run', 'Preview without writing files') { dry_run = true }
end.parse!

posts = 0
total = 0
POSTS_DIR.glob('**/index.md').sort.each do |path|
  content = File.read(path, encoding: 'utf-8')
  m = content.match(FRONTMATTER_RE) or next
  key = path.dirname.relative_path_from(POSTS_DIR).to_s
  next if SKIP_POSTS.any? { |p| key.start_with?(p) }

  body, headings = convert(m[2], key)
  next if headings.empty?
  raise "unexpected diff: #{path}" unless skeleton(body) == skeleton(m[2])

  puts key
  headings.each { |h| puts "    #{h}" }
  File.write(path, m[1] + body, encoding: 'utf-8') unless dry_run
  posts += 1
  total += headings.size
end

puts '---'
puts "#{dry_run ? '対象' : '変更'}: #{posts}記事 #{total}か所"
