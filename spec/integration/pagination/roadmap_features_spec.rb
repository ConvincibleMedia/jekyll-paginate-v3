# frozen_string_literal: true

RSpec.describe 'Pagination integration: roadmap features' do
	def listing_template(path, pagination)
		jekyll_files do
			file path do
				frontmatter(
					pagination_template_frontmatter(
						{
							'title' => 'Listing',
							'permalink' => '/listing/',
							'pagination' => pagination
						}
					)
				)
				contents('Template content')
			end
		end
	end

	it 'consumes a template with zero items when empty is false' do
		files = jekyll_merge(
			post_files(0),
			listing_template(
				'index.md',
				{
					'enabled' => true,
					'items' => 'posts',
					'empty' => false
				}
			)
		)

		jekyll_build(default_site, files: files) do |site,|
			expect(page_by_url(site, '/listing/')).to be_nil
			expect(generated_pagination_pages(site)).to be_empty
		end
	end

	it 'still emits an empty first index when empty is true' do
		files = jekyll_merge(
			post_files(0),
			listing_template(
				'index.md',
				{
					'enabled' => true,
					'items' => 'posts',
					'empty' => true
				}
			)
		)

		jekyll_build(default_site, files: files) do |site,|
			index_page = page_by_url(site, '/listing/')
			expect(index_page).not_to be_nil
			expect(paginator_item_titles(index_page)).to eq([])
		end
	end

	it 'routes page one through page_templates.page1.permalink' do
		files = jekyll_merge(
			post_files(3),
			listing_template(
				'index.md',
				{
					'enabled' => true,
					'items' => 'posts',
					'per_page' => 2,
					'permalink' => 'page/{{ num }}',
					'page_templates' => {
						'page1' => { 'permalink' => 'page/{{ num }}' }
					}
				}
			)
		)

		jekyll_build(default_site, files: files) do |site,|
			page_one = page_by_url(site, '/listing/page/1/')
			page_two = page_by_url(site, '/listing/page/2/')
			expect(page_one).not_to be_nil
			expect(page_two).not_to be_nil
			expect(paginator_index_number(page_one)).to eq(1)
			expect(paginator_reference_number(page_one, 'next')).to eq(2)
		end
	end

	it 'supports zigzag reordering via asc:zigzag' do
		files = jekyll_merge(
			post_files(5),
			listing_template(
				'index.md',
				{
					'enabled' => true,
					'items' => 'posts',
					'per_page' => 10,
					'sort' => 'title asc:zigzag'
				}
			)
		)

		jekyll_build(default_site, files: files) do |site,|
			index_page = page_by_url(site, '/listing/')
			expect(paginator_item_titles(index_page)).to eq(['Post 01', 'Post 05', 'Post 02', 'Post 04', 'Post 03'])
		end
	end

	it 'supports cyclic reordering via asc:cyclic' do
		files = jekyll_merge(
			post_files(5),
			listing_template(
				'index.md',
				{
					'enabled' => true,
					'items' => 'posts',
					'per_page' => 10,
					'sort' => 'title asc:cyclic'
				}
			)
		)

		jekyll_build(default_site, files: files) do |site,|
			index_page = page_by_url(site, '/listing/')
			expect(paginator_item_titles(index_page)).to eq(['Post 03', 'Post 04', 'Post 05', 'Post 01', 'Post 02'])
		end
	end

	it 'supports frequency ordering via asc:frequency' do
		files = jekyll_merge(
			jekyll_merge(
				post_files(3) { { 'audience' => 'devs' } },
				post_files(2, start_day: 10) { { 'audience' => 'users' } }
			),
			listing_template(
				'index.md',
				{
					'enabled' => true,
					'items' => 'posts',
					'per_page' => 10,
					'sort' => 'audience asc:frequency'
				}
			)
		)

		jekyll_build(default_site, files: files) do |site,|
			index_page = page_by_url(site, '/listing/')
			expect(paginator_item_titles(index_page)).to eq(['Post 01', 'Post 02', 'Post 03', 'Post 01', 'Post 02'])
		end
	end

	it 'paginates one template several times when pagination is a list' do
		files = jekyll_merge(
			jekyll_merge(
				post_files(3) { { 'audience' => 'devs' } },
				post_files(2, start_day: 10) { { 'audience' => 'users' } }
			),
			listing_template(
				'index.md',
				[
					{
						'enabled' => true,
						'items' => 'posts',
						'filters' => { 'audience' => 'devs' },
						'per_page' => 5,
						'sort' => 'title asc',
						'permalink' => 'devs/{{ num }}'
					},
					{
						'enabled' => true,
						'items' => 'posts',
						'filters' => { 'audience' => 'users' },
						'per_page' => 5,
						'sort' => 'title asc',
						'permalink' => 'users/{{ num }}'
					}
				]
			)
		)

		jekyll_build(default_site, files: files) do |site,|
			devs_page = page_by_url(site, '/listing/')
			users_page = page_by_url(site, '/listing/users/1/')
			expect(devs_page).not_to be_nil
			expect(users_page).not_to be_nil
			expect(paginator_item_titles(devs_page)).to eq(['Post 01', 'Post 02', 'Post 03'])
			expect(paginator_item_titles(users_page)).to eq(['Post 01', 'Post 02'])
		end
	end
end
