# frozen_string_literal: true

module Jekyll
module Plugins
module PaginateV3
module Pagination

# Core template-pagination pipeline helpers for `Model`.
# Structure: each template resolves items, filters/sorts them, emits
# pages, then wires trail and cross-page paginator references.
class Model

	private
	
	def paginate_template(template, config_sets)
		item_exclusions = pagination_item_exclusions_for_template(template)
		template_route = template_first_page_url(template)

		total_paginated_items = 0
		total_indexes = 0
		collection_replacement_state = nil
		page_one_by_signature = {}
		variants_emitted = false

		config_sets.each_with_index do |(config, template_pagination_source), set_index|
			variants = expand_template_variants(
				template,
				config,
				template_route: template_route,
				template_pagination_source: template_pagination_source,
				item_exclusions: item_exclusions
			)
			if variants.empty?
				log("Template '#{Utils.relative_item_path(template)}' set #{set_index + 1}: grouping/layout expansion produced no variants.", 'debug')
				next
			end
			variants_emitted = true

			variants.each_with_index do |variant, variant_index|
				variant_template = variant['template']
				variant_config = variant['config']
				ensure_distinct_page_one_route!(variant_config) if set_index.positive?
				retain_allowed = set_index.zero? && (variant['retain_source'] || (variants.one? && variant_index.zero?))
				retain_page_one = retain_allowed && retain_source_template_as_page_one?(template, variant_config)
				variant_report = paginate_template_variant(
					variant_template,
					variant_config,
					remove_source_template: set_index.zero? && variant['owns_source_template'] && !retain_page_one,
					retain_page_one: retain_page_one,
					route_base: variant['route_base'],
					route_path: variant['route_path'],
					item_exclusions: item_exclusions,
					items_override: group_index_items_override(variant, page_one_by_signature),
					collection_replacement_state: collection_replacement_state
				)
				page_one_by_signature[variant['signature']] = variant_report['page_one'] if variant['signature']
				collection_replacement_state = variant_report['collection_replacement_state']
				total_paginated_items += variant_report['paginated_items'].to_i
				total_indexes += variant_report['indexes'].to_i
			end
		end

		unless variants_emitted
			@remove_item_lambda.call(template)
			log("Template '#{Utils.relative_item_path(template)}': grouping/layout expansion produced no variants; consumed template without emitting indexes.", 'debug')
		end

		{
			'paginated_items' => total_paginated_items,
			'indexes' => total_indexes
		}
	end

	# Returns the per-template item exclusions required to prevent a
	# template from paginating over itself when pagination templates are
	# otherwise eligible during item resolution.
	def pagination_item_exclusions_for_template(template)
		[template]
	end

	# Expands one template into grouped/layout variants before pagination.
	def expand_template_variants(template, config, template_route:, template_pagination_source:, item_exclusions:)
		expander = Templates::VariantExpander.new(
			site: @site,
			site_config: @site_config,
			template: template,
			template_route: template_route,
			template_config: config,
			template_pagination_source: template_pagination_source,
			merge_template_pagination_lambda: method(:merged_template_pagination_config),
			normalise_template_config_lambda: lambda { |pagination| Config::Normaliser.normalise_template_config(@site_config, pagination) },
			validate_template_config_lambda: method(:validate_required_template_config!),
			resolve_items_lambda: lambda { |raw_search| resolve_items(raw_search, exclude_items: item_exclusions) },
			log_lambda: @active_log_lambda
		)
		expander.expand
	end

	# Runs pagination for one already-expanded template variant.
	def paginate_template_variant(template, config, remove_source_template:, retain_page_one:, route_base:, route_path:, item_exclusions:, items_override: nil, collection_replacement_state:)
		template_path = Utils.relative_item_path(template)
		split_delimiter = config.key?('split') ? config['split'] : @split_delimiter
		sorted_items = if items_override.nil?
						resolve_sorted_items(template_path, config, split_delimiter, item_exclusions)
					else
						apply_item_windowing(items_override, config, template_path)
					end

		if sorted_items.empty? && config['empty'] == false
			@remove_item_lambda.call(template) if remove_source_template || retain_page_one
			log("Template '#{template_path}': no items and `empty: false`; consumed template without emitting indexes.", 'debug')
			return {
				'paginated_items' => 0,
				'indexes' => 0,
				'page_one' => nil,
				'collection_replacement_state' => collection_replacement_state
			}
		end

		emission_template = retain_page_one ? clone_template_for_emission(template) : template
		replace_item_resolution_source!(template, emission_template) if retain_page_one

		page_windows = Utils.build_pagination_windows(sorted_items.length, config['per_page'])
		total_pages = page_windows.length
		validate_numbered_permalink_template!(emission_template, config, total_pages)

		log("Template '#{template_path}': generating #{total_pages} page(s) with per_page=#{config['per_page']} limit=#{config['limit']}.", 'debug')
		page_emission = emit_paginated_pages(
			emission_template,
			config,
			sorted_items,
			page_windows,
			remove_template: remove_source_template,
			retained_page_one: retain_page_one ? template : nil,
			route_base: route_base,
			route_path: route_path,
			collection_replacement_state: collection_replacement_state
		)
		generated_pages = page_emission['pages']
		collection_replacement_state = page_emission['collection_replacement_state']
		register_grouped_set_if_applicable(emission_template, config, generated_pages)
		{
			'paginated_items' => sorted_items.length,
			'indexes' => generated_pages.length,
			'page_one' => generated_pages.first,
			'collection_replacement_state' => collection_replacement_state
		}
	end

	# Multiple paginations on one template share its route. When a later
	# config set leaves `page_templates.page1.permalink` empty, fall back to
	# the set's numbered permalink so page one lands on `page/1`-style
	# routes instead of colliding with the first set's page one.
	def ensure_distinct_page_one_route!(variant_config)
		page_templates = Utils.safe_hash(variant_config['page_templates'])
		page_one_template = Utils.safe_hash(page_templates['page1'])
		return unless page_one_template['permalink'].to_s.strip.empty?

		page_one_template['permalink'] = variant_config['permalink']
		page_templates['page1'] = page_one_template
		variant_config['page_templates'] = page_templates

		bound_templates = variant_config['_placeholder_templates']
		return if bound_templates.nil?

		bound_templates['page_templates'] ||= {}
		bound_templates['page_templates']['page1'] ||= {}
		bound_templates['page_templates']['page1']['permalink'] = Utils.placeholder_template(
			variant_config['permalink'],
			allowed: %w[num max],
			context: 'pagination page1 permalink'
		)
	end

	# Collects the emitted page-one objects of a group-index variant's
	# children so the parent can paginate over them.
	def group_index_items_override(variant, page_one_by_signature)
		return nil unless variant['group_index']

		Utils.arrayify(variant['child_signatures']).map { |signature| page_one_by_signature[signature] }.compact
	end

	# Resolves, filters, sorts and windows the candidate item set for one
	# template variant, logging each stage.
	def resolve_sorted_items(template_path, config, split_delimiter, item_exclusions)
		nested_separator = config['separator'] || @nested_separator
		all_items = resolve_items(config['items'], exclude_items: item_exclusions)
		log("Template '#{template_path}': resolved #{all_items.length} candidate item(s).", 'debug')
		log_item_path_sample("Template '#{template_path}': candidate item sample", all_items)
		filtered_items = Query::Filter.filter_items(
			all_items,
			config['filters'],
			nested_separator: nested_separator,
			equivalents: @equivalents,
			split_delimiter: split_delimiter,
			now_keyword: config.dig('keywords', 'now') || @site_config.dig('keywords', 'now'),
			today_keyword: config.dig('keywords', 'today') || @site_config.dig('keywords', 'today'),
			log_lambda: @active_log_lambda,
			context_label: "Template '#{template_path}'"
		)
		log("Template '#{template_path}': #{filtered_items.length} item(s) after filters=#{config['filters']}.", 'debug')
		log_item_path_sample("Template '#{template_path}': filtered item sample", filtered_items)

		sorted_items = Query::Sorter.apply(
			filtered_items,
			config['sort'],
			nested_separator: nested_separator,
			equivalents: @equivalents,
			split_delimiter: split_delimiter,
			instructions: config['_sort_instructions']
		)
		log("Template '#{template_path}': sorted #{sorted_items.length} item(s) by #{config['sort']} before offset.", 'debug')
		log_item_path_sample("Template '#{template_path}': sorted item sample", sorted_items)

		apply_item_windowing(sorted_items, config, template_path)
	end

	# Applies offset/limit windowing to one resolved item list; shared by
	# source-item resolution and group-index item overrides.
	def apply_item_windowing(sorted_items, config, template_path)
		offset = [config['offset'].to_i, 0].max
		sorted_items = sorted_items.drop(offset)
		log("Template '#{template_path}': #{sorted_items.length} item(s) after offset=#{offset}.", 'debug')
		log_item_path_sample("Template '#{template_path}': offset item sample", sorted_items)

		limit = [config['limit'].to_i, 0].max
		if limit.positive?
			original_item_count = sorted_items.length
			sorted_items = sorted_items.first(limit)
			log("Template '#{template_path}': items limited from #{original_item_count} to #{sorted_items.length} by limit=#{limit}.", 'debug')
		end

		sorted_items
	end

	# Replaces a template with one synthetic page/document per page number.
	def emit_paginated_pages(template, config, items, page_windows, remove_template: true, retained_page_one: nil, route_base:, route_path:, collection_replacement_state: nil)
		if remove_template
			removed_item_state = @remove_item_lambda.call(template)
			collection_replacement_state = build_collection_replacement_state(template, removed_item_state)
		elsif !retained_page_one.nil?
			collection_replacement_state = build_retained_collection_insertion_state(retained_page_one)
		end

		new_pages = []
		total_pages = page_windows.length

		# Generated pages/documents should be processed as ordinary Jekyll
		# items, so we only set frontmatter and never force synthetic URLs.
		index_file = 'index.html'

		page_windows.each do |page_window|
			current_page = page_window['num']
			retaining_current_page = current_page == 1 && !retained_page_one.nil?
			generated = if retaining_current_page
							prepare_retained_page_one(retained_page_one, current_page: current_page, total_pages: total_pages)
						else
							build_generated_item(
								template: template,
								config: config,
								current_page: current_page,
								total_pages: total_pages,
								index_file: index_file
							)
						end

			generated.pager = Paginator.new(
				per_page: config['per_page'],
				items: items,
				current_page: current_page,
				total_pages: total_pages,
				item_keyword: @item_keyword,
				compatibility: config['compatibility'],
				page_windows: page_windows
			)

			prepare_generated_page_data!(generated, template, config, current_page, total_pages, route_base, route_path)

			unless retaining_current_page
				@add_item_lambda.call(
					generated,
					collection_index: collection_insertion_index_for_generated_item(generated, collection_replacement_state)
				)
			end
			action = retaining_current_page ? 'Retained' : 'Emitted'
			log("#{action} pagination page #{current_page}/#{total_pages} at '#{generated.url}' for template '#{Utils.relative_item_path(template)}'.", 'debug')
			new_pages << generated
		end

		bind_paginator_references(new_pages)
		apply_page_trail(new_pages, config)
		{
			'pages' => new_pages,
			'collection_replacement_state' => collection_replacement_state
		}
	end

	# Applies the frontmatter metadata emitted pagination indexes carry:
	# pagination flags, paginator reference, title/permalink and route
	# base/path information.
	def prepare_generated_page_data!(generated, template, config, current_page, total_pages, route_base, route_path)
		generated.data['pagination'] = Utils.safe_hash(generated.data['pagination'])
		generated.data['pagination'].delete('template')
		generated.data['pagination'].delete('enabled')
		generated.data['pagination']['index'] = true

		# Only mark emitted indexes as generated when their source
		# template came from the template-generation pipeline.
		if template.data.dig('paginate_v3', 'generated_template')
			generated.data['pagination']['generated'] = true
		else
			generated.data['pagination'].delete('generated')
		end
		generated.data['paginator'] = generated.pager
		generated.data.delete('paginate_v3')
		generated.data['autogen'] = 'jekyll-paginate-v2' if config['compatibility'] == 'v2'

		assign_generated_page_title!(generated, template, config, current_page, total_pages)
		page_route_path = assign_generated_page_permalink!(generated, template, config, current_page, total_pages)
		generated.data['pagination']['base'] = Utils.normalise_route(route_base)
		generated.data['pagination']['path'] = Utils.join_route_fragments(route_path, page_route_path)
	end

	# Reuses an eligible source page/document while adding the small runtime
	# interface and metadata normally supplied by generated subclasses.
	def prepare_retained_page_one(item, current_page:, total_pages:)
		item.extend(Pages::PagerSupport) unless item.respond_to?(:pager=)
		item.data['pagination_info'] = {
			'curr_page' => current_page,
			'total_pages' => total_pages
		}
		item
	end

	# Clones mutable template presentation state before page one is updated in
	# place, keeping all later page emission based on the original variant.
	def clone_template_for_emission(template)
		cloned_template = template.dup
		# Keep the retained source independent from the snapshot used to emit its later pages.
		cloned_data = Utils.deep_copy(Utils.safe_hash(template.data))
		if cloned_template.respond_to?(:data=)
			cloned_template.data = cloned_data
		else
			cloned_template.instance_variable_set(:@data, cloned_data)
		end
		cloned_template.content = template.content.to_s if cloned_template.respond_to?(:content=)
		cloned_template
	end

	# Builds insertion state for collection-template replacement.
	#
	# The state stores a moving insertion cursor so any generated
	# collection documents can occupy the template's original source slot
	# and then continue immediately after it.
	def build_collection_replacement_state(template, removed_item_state)
		return nil unless collection_template?(template)

		removed_item_state = Utils.safe_hash(removed_item_state)
		return nil if removed_item_state.empty?
		return nil if removed_item_state['collection_label'].to_s != template.collection.label.to_s

		{
			'source_collection_label' => template.collection.label.to_s,
			'next_index' => removed_item_state['index'].to_i
		}
	end

	# Starts insertion immediately after a retained source document so later
	# self-targeted indexes preserve collection ordering without remove/re-add.
	def build_retained_collection_insertion_state(template)
		return nil unless collection_template?(template)

		collection_documents = template.collection.docs
		template_index = collection_documents.index { |document| document.equal?(template) }
		return nil if template_index.nil?

		{
			'source_collection_label' => template.collection.label.to_s,
			'next_index' => template_index + 1
		}
	end

	# Returns the next insertion index for a generated document that
	# belongs in the same collection as the template it replaced.
	def collection_insertion_index_for_generated_item(generated, collection_replacement_state)
		return nil if collection_replacement_state.nil?
		return nil unless generated.is_a?(Jekyll::Document)
		return nil if generated.collection.label.to_s != collection_replacement_state['source_collection_label'].to_s

		insertion_index = collection_replacement_state['next_index'].to_i
		collection_replacement_state['next_index'] = insertion_index + 1
		insertion_index
	end

	# Builds one generated index object according to configured collection mode.
	def build_generated_item(template:, config:, current_page:, total_pages:, index_file:)
		target_mode = collection_target_mode_for_page(template, config, current_page)
		target_collection = collection_target_for_page(template, target_mode)

		case target_mode
		when Config::COLLECTION_TARGET_PAGES
			Pages::Page.new(template, current_page, total_pages, index_file)
		when Config::COLLECTION_TARGET_SHADOW
			Pages::ShadowPage.new(
				template,
				current_page,
				total_pages,
				index_file,
				collection: collection_template?(template) ? template.collection : nil
			)
		else
			if target_collection.nil?
				raise ArgumentError, "Unable to resolve collection target '#{target_mode}' for template '#{Utils.relative_item_path(template)}'."
			end

			Pages::Document.new(
				template,
				current_page,
				total_pages,
				index_file,
				collection: target_collection
			)
		end
	end

	# Resolves one normalised collection mode for a generated page number.
	def collection_target_mode_for_page(template, config, current_page)
		targets = Utils.arrayify(config['collection']).map(&:to_s).map(&:strip).reject(&:empty?)
		targets = [Config::COLLECTION_TARGET_SELF, Config::COLLECTION_TARGET_SHADOW] if targets.empty?
		target = current_page == 1 ? targets.first : targets.last

		normalise_collection_target_for_template(template, target)
	end

	# Resolves one collection object for collection-targeted modes.
	def collection_target_for_page(template, target_mode)
		case target_mode
		when Config::COLLECTION_TARGET_SELF
			return template.collection if collection_template?(template)
		when Config::COLLECTION_TARGET_CLONE
			return clone_collection_for(template.collection) if collection_template?(template)
		when Config::COLLECTION_TARGET_PAGES, Config::COLLECTION_TARGET_SHADOW
			return nil
		end

		ensure_collection_exists(target_mode)
	end

	# Converts abstract target modes to executable runtime modes.
	def normalise_collection_target_for_template(template, target_mode)
		value = target_mode.to_s.strip
		value = Config::COLLECTION_TARGET_PAGES if value.empty?
		return value unless [Config::COLLECTION_TARGET_SELF, Config::COLLECTION_TARGET_SHADOW, Config::COLLECTION_TARGET_CLONE].include?(value)
		return Config::COLLECTION_TARGET_PAGES unless collection_template?(template)
		return value if value == Config::COLLECTION_TARGET_SELF
		return value if value == Config::COLLECTION_TARGET_CLONE

		Config::COLLECTION_TARGET_SHADOW
	end

	# Determines whether page one can keep the source object's exact identity
	# while honouring the effective output target.
	def retain_source_template_as_page_one?(template, config)
		target_mode = collection_target_mode_for_page(template, config, 1)
		return target_mode == Config::COLLECTION_TARGET_SELF if template.is_a?(Jekyll::Document)
		return target_mode == Config::COLLECTION_TARGET_PAGES if template.is_a?(Jekyll::Page)

		false
	end

	# Returns true when a template is a collection document.
	def collection_template?(template)
		template.is_a?(Jekyll::Document)
	end

	# Resolves or creates clone collection (`<source>_indexes`) for one source.
	def clone_collection_for(source_collection)
		source_label = source_collection.label.to_s
		return @clone_collection_cache[source_label] if @clone_collection_cache.key?(source_label)

		clone_label = "#{source_label}_indexes"
		collection = ensure_collection_exists(clone_label, clone_of: source_label)
		@clone_collection_cache[source_label] = collection
	end

	# Resolves a named collection, optionally creating and cloning config.
	def ensure_collection_exists(collection_label, clone_of: nil)
		label = collection_label.to_s.strip
		return nil if label.empty?

		collections = @site.collections
		return collections[label] if collections.key?(label)

			if clone_of.nil?
				raise ArgumentError, "Unknown collection '#{label}' configured in pagination.collection."
			end

		ensure_collection_config!(label, clone_of)
		collection = Jekyll::Collection.new(@site, label)
		collections[label] = collection
		collection
	end

	# Copies collection and default config entries for clone collections.
	def ensure_collection_config!(clone_label, source_label)
		@site.config['collections'] ||= {}
		source_config = Utils.safe_hash(@site.config['collections'][source_label])
		@site.config['collections'][clone_label] = Utils.deep_copy(source_config)

		@site.config['defaults'] = Utils.arrayify(@site.config['defaults'])
		source_defaults = @site.config['defaults'].select do |entry|
			scope = Utils.safe_hash(Utils.safe_hash(entry)['scope'])
			scope['type'].to_s == source_label
		end

		source_defaults.each do |entry|
			clone_entry = Utils.deep_copy(entry)
			clone_entry['scope'] ||= {}
			clone_entry['scope']['type'] = clone_label
			@site.config['defaults'] << clone_entry
		end

		frontmatter_defaults = @site.frontmatter_defaults if @site.respond_to?(:frontmatter_defaults)
		frontmatter_defaults.reset if frontmatter_defaults.respond_to?(:reset)
	end

	# Attaches a compact neighbourhood of page links around each generated
	# page when `trail.before/after` is configured.
	def apply_page_trail(generated_pages, config)
		return if generated_pages.length <= 1
		return unless config['trail'].is_a?(Hash)

		before = [config['trail']['before'].to_i, 0].max
		after = [config['trail']['after'].to_i, 0].max
		return if before.zero? && after.zero?

		trail_size = before + after + 1
		log("Applying page trail with before=#{before} after=#{after} size=#{trail_size} across #{generated_pages.length} generated page(s).", 'debug')

		generated_pages.each do |page|
			assign_page_trail!(page, generated_pages, before, trail_size)
		end
	end

	# Computes the trail window for one generated page and attaches the
	# matching trail references to its paginator.
	def assign_page_trail!(page, generated_pages, before, trail_size)
		current_page_number = page.pager.current.num
		range_start = [current_page_number - before - 1, 0].max
		range_end = [range_start + trail_size, generated_pages.length].min

		# When near the end, shift left so the trail remains the configured size.
		if range_end - range_start < trail_size
			range_start = [range_start - (trail_size - (range_end - range_start)), 0].max
		end

		page.pager.trail = generated_pages[range_start...range_end].each_with_index.map do |trail_page, index|
			trail_number = range_start + index + 1
			is_current_page = trail_number == current_page_number

			page.pager.build_trail_reference(
				page_number: trail_number,
				page_object: is_current_page ? nil : trail_page,
				current: is_current_page,
				distance: trail_number - current_page_number
			)
		end
		log("Assigned trail to page #{current_page_number}: range_start=#{range_start + 1} range_end=#{range_end}.", 'debug')
	end

	# Populates paginator neighbour references once all pages are created.
	def bind_paginator_references(generated_pages)
		return if generated_pages.empty?

		generated_pages.each_with_index do |page, index|
			page.pager.bind_pages(
				current_page_object: page,
				previous_page_object: index.positive? ? generated_pages[index - 1] : nil,
				next_page_object: index < generated_pages.length - 1 ? generated_pages[index + 1] : nil,
				first_page_object: generated_pages.first,
				last_page_object: generated_pages.last
			)
		end
	end

	# Registers generated index sets so cross-set navigation can be
	# attached after all templates are emitted.
	def register_grouped_set_if_applicable(template, config, generated_pages)
		return if generated_pages.nil? || generated_pages.empty?

		group_metadata_entries = Utils.arrayify(template.data.dig('paginate_v3', 'groups')).map { |entry| Utils.safe_hash(entry) }.reject(&:empty?)
		return if group_metadata_entries.empty?

		group_metadata_entries.each do |metadata|
			register_grouped_set_entry(metadata, config, generated_pages)
		end
	end

	# Registers one grouped-set metadata entry against its set id so cross-
	# set navigation can be attached after all templates are emitted.
	def register_grouped_set_entry(metadata, config, generated_pages)
		set_id = metadata['set_id'].to_s
		# Ignore incomplete metadata entries; grouped navigation requires a set id.
		return if set_id.empty?

		@generated_index_sets[set_id] ||= []
		@generated_index_sets[set_id] << {
			'pages' => generated_pages,
			'count' => generated_pages.first.pager.total_item_count,
			'start' => metadata['start'],
			'end' => metadata['end'],
			'order' => metadata['order'].to_i,
			'other' => !!metadata['other'],
			'depth' => metadata['depth'].to_i,
			'index_key' => metadata['key'].to_s,
			'sort_direction' => grouped_set_sort_direction(config, metadata['key'].to_s),
			'log_lambda' => @active_log_lambda,
			'debug_enabled' => !!config['debug']
		}
	end
end

end
end
end
end
