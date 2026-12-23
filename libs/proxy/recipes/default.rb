Env.dump(self, *Default.defaults(self), repo: Default.name(self))

Common.directories(self, [ node['proxy']['dir']['app'], node['proxy']['dir']['config'], node['proxy']['dir']['logs'], "#{node['proxy']['dir']['certs']}/caddy" ] )

package 'golang-go'

ruby_block "get_xcaddy" do block do
  xcaddy_updated = Utils.install(self, owner: 'caddyserver', repo: 'xcaddy', app_dir: node['proxy']['dir']['app'], strip_components: 0)
  caddy_bin = "#{node['proxy']['dir']['app']}/caddy"
  ionos_module_present = ::File.exist?(caddy_bin) && ::IO.popen([caddy_bin, 'list-modules'], &:read).include?('dns.providers.ionos')
  node.run_state['proxy_build'] = xcaddy_updated || !ionos_module_present
end end

execute 'build_caddy' do
  command [ "#{node['proxy']['dir']['app']}/xcaddy build",
    Array(node['proxy']['modules']).compact.map { |m| "--with #{m}" }.join(' '),
    "--output #{node['proxy']['dir']['app']}/caddy" ].reject(&:empty?).join(' ')
  user node['app']['user']
  only_if { node.run_state['proxy_build'] }
  action :run
end

ruby_block 'proxmox_containers' do
  block do
    node.run_state['proxy_hosts'] = Array(Utils.proxmox(node, 'lxc')).map do |state|
      config = Utils.proxmox(node, "lxc/#{state['vmid']}/config")
      ip = config&.dig('net0')&.match(/ip=([\\d\\.]+)/)&.[](1) || "404"
      "#{state['name']}.#{node['proxy']['config']['domain']} #{ip} #{state['name']}"
    end
  end
end

remote_directory node['proxy']['dir']['config'] do
  source 'config'
  owner node['app']['user']
  group node['app']['group']
  mode '0775'
  files_mode '0664'
end

gitea_domain = Env.get(self, 'gitea_domain').to_s.strip
ionos_api_token = Env.get(self, 'ionos_api_token').to_s.strip
raise 'IONOS_API_TOKEN is required when GITEA_DOMAIN is configured for DNS-01 validation' if gitea_domain.present? && ionos_api_token.blank?

template "#{node['proxy']['dir']['certs']}/caddy/ionos.env" do
  source 'ionos.env.erb'
  owner node['app']['user']
  group node['app']['group']
  mode '0600'
  variables(api_token: ionos_api_token)
end

template "#{node['proxy']['dir']['app']}/Caddyfile" do
  source 'Caddyfile.erb'
  owner node['app']['user']
  group node['app']['group']
  mode   '0644'
  variables( hosts: lazy { node.run_state['proxy_hosts'] || [] },  app_dir: node['proxy']['dir']['app'],
    config_dir: node['proxy']['dir']['config'], log_dir: node['proxy']['dir']['logs'], logs_roll_size: node['proxy']['logs']['roll_size'],
    logs_roll_keep: node['proxy']['logs']['roll_keep'], logs_roll_for: node['proxy']['logs']['roll_for'],
    internal: node['proxy']['config']['internal'],
    gitea_domain: gitea_domain,
    gitea_upstream: Env.get(self, 'gitea_upstream').to_s.strip.presence || '192.168.3.25:8080',
    acme_email: Env.get(self, 'lets_encrypt_email').to_s.strip )
end

Common.application(self, cookbook_name, actions: [:start, :enable],
  exec: "#{node['proxy']['dir']['app']}/caddy run --config #{node['proxy']['dir']['app']}/Caddyfile",
  subscribe: ["template[#{node['proxy']['dir']['app']}/Caddyfile]", "template[#{node['proxy']['dir']['certs']}/caddy/ionos.env]", "remote_directory[#{node['proxy']['dir']['config']}]"],
  unit: { 'Unit' => { 'Wants' => 'share.service', 'After' => 'network.target share.service' },
    'Service' => { 'AmbientCapabilities' => 'CAP_NET_BIND_SERVICE',
      'EnvironmentFile' => "#{node['proxy']['dir']['certs']}/caddy/ionos.env" } } )
