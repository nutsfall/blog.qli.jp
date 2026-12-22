#!/usr/bin/env ruby
# frozen_string_literal: true

# Processes newly imported Medium posts:
#   1. Removes duplicate H3 title at top of body
#   2. Localizes all Medium CDN images:
#        - first image, before body text → cover.{ext} + cover: frontmatter
#        - otherwise                     → local file + inline {{< figure >}}
#   3. Shifts heading levels so that the top-level heading in the body is ## (ADR-0026)
#   4. Normalizes the frontmatter title to NFC (Medium titles come with decomposed dakuten)
#   5. Prints auto_tagger.rb --extract output for all Medium posts (Medium tags are not curated);
#      the Claude Code session generates tags and applies them via --apply
#
# Usage: ruby scripts/process_new_posts.rb [--dry-run]
# Run after: git pull

require 'pathname'
require 'yaml'
require 'uri'
require 'net/http'
require 'open3'
require 'optparse'
require 'set'

REPO_ROOT   = Pathname.new(__dir__).parent
POSTS_DIR   = REPO_ROOT / 'content' / 'posts'
RUBY_BIN    = '/opt/homebrew/opt/ruby/bin/ruby'
AUTO_TAGGER = Pathname.new(__dir__) / 'auto_tagger.rb'

# Mediumインポートを行うGitHub Actionのcommitter。この人しか触っていない記事＝未処理
IMPORT_BOT_EMAIL = 'action@github.com'

MEDIUM_IMG_RE   = /https?:\/\/cdn-images-1\.medium\.com\/[^\s\)"]+/
MEDIUM_PIXEL_RE = /\n*!\[\]\(https?:\/\/medium\.com\/_\/stat\?[^\s\)]*\)\n?/
NBSP            = " "

class PostProcessor
  def initialize(dry_run:)
    @dry_run   = dry_run
    @processed = []
    @needs_tag = []
  end

  def run
    targets = find_targets
    if targets.empty?
      puts "処理対象なし"
      return
    end

    puts "対象: #{targets.size}件 #{'(DRY RUN)' if @dry_run}"
    puts "---"

    targets.each { |path| process(path) }

    unless @needs_tag.empty?
      puts "---"
      puts "タグ付けが必要です。以下のJSONからタグを生成し、auto_tagger.rb --apply で適用してください:"
      system(RUBY_BIN, AUTO_TAGGER.to_s, '--extract', *@needs_tag.map(&:to_s))
    end

    puts "---"
    puts "完了: #{@processed.size}件処理"
  end

  private

  def find_targets
    POSTS_DIR.glob('**/*.md').select do |path|
      content = File.read(path, encoding: 'utf-8') rescue next
      next false unless content.match?(/^source:\s*["']?medium/)

      content.match?(MEDIUM_IMG_RE) || content.match?(MEDIUM_PIXEL_RE) ||
        untouched_paths.include?(path.relative_path_from(REPO_ROOT).to_s)
    end.sort
  end

  # インポート以降まだ手を入れていない記事のパス集合。
  # 画像のない記事は残りの処理（重複H3削除・タグ付け）も必要なので、画像の有無では判定できない
  def untouched_paths
    @untouched_paths ||= begin
      out, _ = Open3.capture2('git', '-C', REPO_ROOT.to_s, 'log', '--no-renames',
                              '--format=%x00%ae', '--name-only', '--', 'content/posts')
      emails = Hash.new { |h, k| h[k] = [] }
      current = nil
      out.each_line do |line|
        line = line.chomp
        if line.start_with?("\0")
          current = line[1..]
        elsif !line.empty?
          emails[line] << current
        end
      end
      POSTS_DIR.glob('**/*.md').filter_map do |path|
        rel = path.relative_path_from(REPO_ROOT).to_s
        authors = emails[rel].uniq
        rel if authors.empty? || authors == [IMPORT_BOT_EMAIL]
      end.to_set
    end
  end

  def process(path)
    content = File.read(path, encoding: 'utf-8')
    return unless content =~ /\A(---\s*\n)(.*?)(\n---\s*\n)(.*)\z/m

    fm_open, fm_body, fm_close, body = $1, $2, $3, $4
    fm    = YAML.safe_load(fm_body, permitted_classes: [Date, Time]) || {}
    title = normalize_for_compare(fm['title'].to_s)

    new_fm   = fm_body.dup
    new_body = body.dup
    changes  = []

    # 0. Mediumの計測ピクセル画像を除去
    if new_body.match?(MEDIUM_PIXEL_RE)
      new_body.gsub!(MEDIUM_PIXEL_RE, "\n")
      changes << "計測ピクセル除去"
    end

    # 1. 冒頭の重複H3タイトル削除（画像判定より先に行う）
    if title && !title.empty?
      h3_match = new_body.lstrip.match(/\A(### (.+))\n/)
      if h3_match
        h3_title = normalize_for_compare(h3_match[2])
        if h3_title == title
          new_body.sub!(/\A\s*### #{Regexp.escape(h3_match[2])}\n\n?/, '')
          changes << "重複タイトル削除"
        end
      end
    end

    # 2. 画像のローカル化: 本文より前なら cover、後ろならインライン figure
    #    cover判定は最初の画像のみ（2枚目以降は位置によらずインライン扱い）
    first_image = true
    while (img_match = new_body.match(/^!\[\]\((#{MEDIUM_IMG_RE})\)[^\n]*(?:\n|\z)/))
      img_url  = img_match[1]
      img_line = img_match[0]
      is_cover = first_image && new_body[0...img_match.begin(0)].strip.empty?
      first_image = false

      # キャプション検出: 画像行の直後（空行1つ挟んでも可）の短い行、次が空行
      caption = nil
      caption_line = nil
      after_img = new_body[img_match.end(0)..]
      if (cap_m = after_img.match(/\A(\n?)([^\n]{1,200})\n(?:\n|\z)/))
        text = cap_m[2].strip.gsub(NBSP, ' ')
        unless text.empty? || text.start_with?('#', '!', '[')
          caption      = text
          caption_line = "#{cap_m[1]}#{cap_m[2]}\n"
        end
      end

      if is_cover
        ext = File.extname(URI.parse(img_url).path)
        ext = '.png' if ext.empty? || ext.length > 5
        filename = "cover#{ext}"

        download(img_url, path.dirname / filename) unless @dry_run

        unless new_fm.include?('cover:')
          cover_block  = "cover:\n  image: \"#{filename}\""
          cover_block += "\n  caption: \"#{caption.gsub('"', '\\"')}\"" if caption
          new_fm = new_fm.sub(/^(draft:.*)$/, "\\1\n#{cover_block}")
        end

        new_body.sub!(img_line, '')
        new_body.sub!(caption_line, '') if caption_line
        new_body.sub!(/\A\n+/, '')
        changes << "cover画像ローカル化(#{filename})"
      else
        filename = File.basename(URI.parse(img_url).path).gsub(/[^\w.\-]/, '_')
        filename = "image#{File.extname(filename)}" if filename.sub(/\..*\z/, '').empty?

        download(img_url, path.dirname / filename) unless @dry_run

        figure  = "{{< figure src=\"#{filename}\""
        figure += " caption=\"#{caption.gsub('"', '\\"')}\"" if caption
        figure += " >}}\n"

        new_body.sub!(img_line, figure)
        new_body.sub!(caption_line, '') if caption_line
        changes << "インライン画像ローカル化(#{filename})"
      end
    end # while

    # 3. 見出しレベルを ## 始まりにそろえる（重複タイトル削除の後に行う。ADR-0026）
    shifted = normalize_headings(new_body)
    if shifted != new_body
      new_body = shifted
      changes << "見出しレベル調整"
    end

    # 4. タイトルをNFCに正規化（Mediumのタイトルは濁点・半濁点が分離したNFDで届く。ADR-0021）
    title_line = new_fm[/^title:.*$/]
    if title_line && title_line != title_line.unicode_normalize(:nfc)
      new_fm = new_fm.sub(title_line, title_line.unicode_normalize(:nfc))
      changes << "タイトルNFC正規化"
    end

    # 5. Medium記事は常にauto_taggerにかける（Mediumのタグはルール未準拠）
    @needs_tag << path

    if changes.any?
      File.write(path, "#{fm_open}#{new_fm}#{fm_close}#{new_body}", encoding: 'utf-8') unless @dry_run
      puts "#{path.relative_path_from(POSTS_DIR)}: #{changes.join(', ')}"
      @processed << path
    end
  rescue => e
    $stderr.puts "ERROR #{path}: #{e.message}"
  end

  # 最上位の見出しが ## になるよう、相対的な階層を保って繰り上げる。コードブロック内は対象外
  def normalize_headings(body)
    in_code = false
    lines = body.lines
    headings = lines.each_index.select do |i|
      if lines[i].lstrip.start_with?('```')
        in_code = !in_code
        next false
      end
      !in_code && lines[i].match?(/\A\#{1,6}\s/)
    end
    shift = (headings.map { |i| lines[i][/\A#+/].size }.min || 2) - 2
    return body if shift <= 0

    headings.each { |i| lines[i] = lines[i][shift..] }
    lines.join
  end

  # MediumのH3とfrontmatterのtitleは同じ文字列でも表現が揺れる（NFD/NFC、通常スペース/NBSP）
  def normalize_for_compare(str)
    str.strip.unicode_normalize(:nfc).gsub(NBSP, ' ').downcase
  end

  def download(url, dest)
    uri = URI.parse(url)
    10.times do
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                      open_timeout: 10, read_timeout: 30) do |http|
        res = http.get(uri.request_uri, 'User-Agent' => 'Mozilla/5.0')
        case res
        when Net::HTTPSuccess
          raise "Empty response: #{url}" if res.body.empty?
          File.binwrite(dest, res.body)
          return
        when Net::HTTPRedirection
          uri = URI.join(uri, res['location'])
        else
          raise "HTTP #{res.code}: #{url}"
        end
      end
    end
    raise "Too many redirects: #{url}"
  end
end

options = { dry_run: false }
OptionParser.new do |opts|
  opts.banner = "Usage: process_new_posts.rb [--dry-run]"
  opts.on('--dry-run', 'Preview without writing files') { options[:dry_run] = true }
end.parse!

PostProcessor.new(dry_run: options[:dry_run]).run
