# frozen_string_literal: true

RSpec.describe 'Pagination integration: group indexes' do
	def grouped_site_files(group_indexes)
		jekyll_merge(
			jekyll_merge(
				post_files(2) { { 'category' => 'news', 'subcategory' => 'guides' } },
				post_files(1, start_day: 3) { { 'category' => 'news', 'subcategory' => 'reviews' } }
			),
			jekyll_merge(
				post_files(1, start_day: 4) { { 'category' => 'tech', 'subcategory' => 'guides' } },
				jekyll_files do
					file 'grouped.md' do
						frontmatter(
							pagination_template_frontmatter(
								{
									'layout' => 'listing',
									'permalink' => '/legacy/',
									'title' => 'Grouped Listing',
									'pagination' => {
										'enabled' => true,
										'items' => 'posts',
										'per_page' => 10,
										'group' => 'category,subcategory',
										'permalink' => 'catalogue/:category/:subcategory page/:num',
										'group_indexes' => group_indexes
									}
								}
							)
						)
						contents('Template content')
					end
				end
			)
		)
	end

	it 'emits intermediate and root group indexes paginating child page-one objects' do
		jekyll_build(default_site, files: grouped_site_files(true)) do |site,|
			leaf_news_guides = page_by_url(site, '/legacy/catalogue/news/guides/')
			leaf_news_reviews = page_by_url(site, '/legacy/catalogue/news/reviews/')
			leaf_tech_guides = page_by_url(site, '/legacy/catalogue/tech/guides/')
			index_news = page_by_url(site, '/legacy/catalogue/news/')
			index_tech = page_by_url(site, '/legacy/catalogue/tech/')
			index_root = page_by_url(site, '/legacy/')

			expect(leaf_news_guides).not_to be_nil
			expect(leaf_news_reviews).not_to be_nil
			expect(leaf_tech_guides).not_to be_nil
			expect(index_news).not_to be_nil
			expect(index_tech).not_to be_nil
			expect(index_root).not_to be_nil

			# Intermediate indexes paginate their child subcategory page-ones.
			expect(index_news.pager.to_h['items'].map { |item| normalise_url_for_match(item.url) }).to eq(
				['/legacy/catalogue/news/guides', '/legacy/catalogue/news/reviews']
			)
			expect(index_tech.pager.to_h['items'].map { |item| normalise_url_for_match(item.url) }).to eq(['/legacy/catalogue/tech/guides'])

			# The root index paginates the category page-ones.
			expect(index_root.pager.to_h['items'].map { |item| normalise_url_for_match(item.url) }).to eq(
				['/legacy/catalogue/news', '/legacy/catalogue/tech']
			)

			# Group indexes carry the marker; leaves do not.
			expect(index_root.data.dig('pagination', 'group_index')).to eq(true)
			expect(index_news.data.dig('pagination', 'group_index')).to eq(true)
			expect(leaf_news_guides.data.dig('pagination', 'group_index')).not_to eq(true)
		end
	end

	it 'honours group_indexes per_page overrides on group indexes' do
		files = grouped_site_files({ 'per_page' => 1, 'levels' => { 'category' => 1 } })

		jekyll_build(default_site, files: files) do |site,|
			index_root_page_one = page_by_url(site, '/legacy/')
			index_root_page_two = page_by_url(site, '/legacy/page/2/')
			index_news = page_by_url(site, '/legacy/catalogue/news/')
			index_news_page_two = page_by_url(site, '/legacy/catalogue/news/page/2/')

			expect(index_root_page_one).not_to be_nil
			expect(index_root_page_two).not_to be_nil
			expect(index_root_page_one.pager.to_h['items'].map { |item| normalise_url_for_match(item.url) }).to eq(['/legacy/catalogue/news'])
			expect(index_root_page_two.pager.to_h['items'].map { |item| normalise_url_for_match(item.url) }).to eq(['/legacy/catalogue/tech'])

			expect(index_news).not_to be_nil
			expect(index_news_page_two).not_to be_nil
			expect(index_news.pager.to_h['items'].map { |item| normalise_url_for_match(item.url) }).to eq(['/legacy/catalogue/news/guides'])
			expect(index_news_page_two.pager.to_h['items'].map { |item| normalise_url_for_match(item.url) }).to eq(['/legacy/catalogue/news/reviews'])
		end
	end

	it 'keeps current behaviour when group_indexes is disabled' do
		jekyll_build(default_site, files: grouped_site_files(false)) do |site,|
			expect(page_by_url(site, '/legacy/catalogue/news/guides/')).not_to be_nil
			expect(page_by_url(site, '/legacy/catalogue/news/')).to be_nil
			expect(page_by_url(site, '/legacy/')).to be_nil
		end
	end

	it 'honours an explicit enabled: false inside hash config' do
		files = grouped_site_files({ 'enabled' => false, 'per_page' => 1 })

		jekyll_build(default_site, files: files) do |site,|
			expect(page_by_url(site, '/legacy/catalogue/news/guides/')).not_to be_nil
			expect(page_by_url(site, '/legacy/catalogue/news/')).to be_nil
			expect(page_by_url(site, '/legacy/')).to be_nil
		end
	end

	it 'emits a root group index for single-level grouping' do
		files = jekyll_merge(
			post_files(2) { { 'category' => 'news' } },
			post_files(1, start_day: 3) { { 'category' => 'tech' } }
		)
		files = jekyll_merge(
			files,
			jekyll_files do
				file 'grouped.md' do
					frontmatter(
						pagination_template_frontmatter(
							{
								'layout' => 'listing',
								'permalink' => '/legacy/',
								'title' => 'Grouped Listing',
								'pagination' => {
									'enabled' => true,
									'items' => 'posts',
									'per_page' => 10,
									'group' => 'category',
									'permalink' => 'catalogue/:category page/:num',
									'group_indexes' => true
								}
							}
						)
					)
					contents('Template content')
				end
			end
		)

		jekyll_build(default_site, files: files) do |site,|
			leaf_news = page_by_url(site, '/legacy/catalogue/news/')
			leaf_tech = page_by_url(site, '/legacy/catalogue/tech/')
			index_root = page_by_url(site, '/legacy/')

			expect(leaf_news).not_to be_nil
			expect(leaf_tech).not_to be_nil
			expect(index_root).not_to be_nil
			expect(index_root.pager.to_h['items'].map { |item| normalise_url_for_match(item.url) }).to eq(
				['/legacy/catalogue/news', '/legacy/catalogue/tech']
			)
			expect(index_root.data.dig('pagination', 'group_index')).to eq(true)
		end
	end

	it 'accepts per-level overrides keyed by numeric depth and root' do
		files = grouped_site_files({ 'levels' => { '1' => 1, 'root' => 2 } })

		jekyll_build(default_site, files: files) do |site,|
			# Depth 1 (category) override: two subcategory page-ones -> two pages.
			expect(page_by_url(site, '/legacy/catalogue/news/')).not_to be_nil
			expect(page_by_url(site, '/legacy/catalogue/news/page/2/')).not_to be_nil

			# Root override of 2 fits both categories on one page.
			index_root = page_by_url(site, '/legacy/')
			expect(index_root).not_to be_nil
			expect(page_by_url(site, '/legacy/page/2/')).to be_nil
			expect(index_root.pager.to_h['total_items']).to eq(2)
		end
	end

	it 'applies offset and limit windowing to group-index items' do
		files = grouped_site_files(true)
		files = jekyll_merge(
			files,
			jekyll_files do
				file 'grouped.md' do
					frontmatter(
						pagination_template_frontmatter(
							{
								'layout' => 'listing',
								'permalink' => '/offset/',
								'title' => 'Grouped Listing',
								'pagination' => {
									'enabled' => true,
									'items' => 'posts',
									'per_page' => 10,
									'offset' => 1,
									'group' => 'category,subcategory',
									'permalink' => 'catalogue/:category/:subcategory page/:num',
									'group_indexes' => true
								}
							}
						)
					)
					contents('Template content')
				end
			end
		)

		jekyll_build(default_site, files: files) do |site,|
			index_news = page_by_url(site, '/offset/catalogue/news/')
			index_root = page_by_url(site, '/offset/')

			# offset=1 drops the first child from each group index.
			expect(index_news.pager.to_h['items'].map { |item| normalise_url_for_match(item.url) }).to eq(
				['/offset/catalogue/news/reviews']
			)
			expect(index_root.pager.to_h['items'].map { |item| normalise_url_for_match(item.url) }).to eq(
				['/offset/catalogue/tech']
			)
		end
	end

	it 'exposes child paginators on group-index items for nested layouts' do
		jekyll_build(default_site, files: grouped_site_files(true)) do |site,|
			index_news = page_by_url(site, '/legacy/catalogue/news/')
			child_page_one = index_news.pager.to_h['items'].first

			# The item is a generated page carrying its own leaf paginator.
			expect(child_page_one.pager.to_h['total_items']).to eq(2)
			expect(child_page_one.pager.to_h['items'].length).to eq(2)
		end
	end
end
