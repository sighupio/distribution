
- name: Gather needed information for updating control-plane and nodes labels and annotations
  hosts: nodes, control_plane
  tasks:
    # TODO: furyctl has already checked for this secret, maybe we can pass it on from furyctl to the template engine
    # somehow instead of downloading it again.
    - name: Get previous cluster configuration
      delegate_to: localhost
      ansible.builtin.command: "{{ .paths.kubectl }} {{" get secrets -n kube-system furyctl-config -o jsonpath='{.data.config}' --kubeconfig={{ kubernetes_kubeconfig_path }}admin.conf" }}"
      register: previous_state
      # We ignore the secret not found error because when we init the cluster the secret does not exist yet, so the command fails.
      # Notice that all conditions must be true.
      failed_when:
        - previous_state.rc != 0
        - '"Error from server (NotFound): secrets \"furyctl-config\" not found" not in previous_state.stderr'
      # This is common for all the nodes, just run it once.
      run_once: true
      # Sometimes loadbalancers take some time to realize that the API server is ready, so we retry a few times.
      retries: 3
      delay: 5

    - name: Deserialize previous cluster configuration into a variable
      delegate_to: localhost
      ansible.builtin.set_fact:
        furyctl_yaml: "{{ "{{ previous_state.stdout | b64decode | from_yaml }}" }}"
      when: previous_state.rc == 0 and previous_state.stdout != "null"
      # This is common for all the nodes, just run it once.
      run_once: true

- name: Preparing control-plane labels and annotations
  hosts: control_plane
  tasks:
    - name: Format control-plane labels and annotations for usage with kubectl
      vars:
        # We calculate the removed labels and annotations so we can pass them as parameters with the appended `-` to delete them from the nodes.
        # If they were not defined in the previous configuration we default to an empty list for calculating the difference.
        # We use the `reject` filter to remove the role label in case it was added manually, so it does not get removed.
        removed_cp_labels: "{{ "{{ furyctl_yaml.spec.kubernetes.controlPlane.labels | default([], true) | difference(kubernetes_node_labels|default([], true)) | reject('match', 'node-role.kubernetes.io/control-plane') }}" }}"
        removed_cp_annotations: "{{ "{{ furyctl_yaml.spec.kubernetes.controlPlane.annotations | default([], true) | difference(kubernetes_node_annotations|default([], true)) }}" }}"
      ansible.builtin.set_fact:
        # We apply all the labels defined in the new configuration and delete the removed ones. We don't care if the rest are new or existed before, we just overwrite.
        node_labels: "{{ "{% for l in kubernetes_node_labels|default([], true) %}{{l}}={{kubernetes_node_labels[l]}} {% endfor %}{% for rl in removed_cp_labels %}{{rl}}- {% endfor %}" }}"
        node_annotations: "{{ "{% for a in kubernetes_node_annotations|default([], true) %} {{a}}={{kubernetes_node_annotations[a]|quote}} {% endfor %} {% for ra in removed_cp_annotations %}{{ra}}- {% endfor %}" }}"
      # We run this once because labels are common for all the control plane hosts.
      run_once: true

    - name: Format control-plane taints for usage with kubectl
      vars:
        # kubeadm adds this taint when `taints` is missing or null. An empty list means no taints.
        default_cp_taints:
          - key: node-role.kubernetes.io/control-plane
            effect: NoSchedule
        previous_cp_taints_raw: "{{ "{{ furyctl_yaml.spec.kubernetes.controlPlane.taints | default(None) }}" }}"
      ansible.builtin.set_fact:
        # On the first apply there is nothing to remove.
        previous_taints: "{{ "{{ [] if furyctl_yaml is not defined else (default_cp_taints if previous_cp_taints_raw is none else previous_cp_taints_raw) }}" }}"
        desired_taints: "{{ "{{ default_cp_taints if (kubernetes_taints | default(None)) is none else kubernetes_taints }}" }}"
        # Without `taints`, add the default taint again only if the previous configuration had `taints`.
        # Otherwise keep the node as it is: the default taint may have been removed by hand, e.g. on a single node cluster.
        applied_taints: "{{ "{{ kubernetes_taints if (kubernetes_taints | default(None)) is not none else (default_cp_taints if furyctl_yaml is defined and previous_cp_taints_raw is not none else []) }}" }}"
      run_once: true

- name: Preparing nodes labels and annotations
  hosts: nodes
  tasks:
    - name: Format nodes labels and annotations for usage with kubectl
      vars:
        # For the nodes we can't access directly the labels and annotations properties like we do for the control plane members
        # because nodes is a list of node groups.
        # We need to identify which element of the `nodes` list is the right one for this node.
        node_group_details: "{{ "{{ furyctl_yaml.spec.kubernetes.nodeGroups | selectattr('name', '==', kubernetes_role) | first }}" }}"
        # We calculate the removed labels and annotations accessing the element of the `nodes` property we got in the previous line.
        # We use the `reject` filter to remove the role label in case it was added manually, so it does not get removed.
        node_role_label: {{ "node-role.kubernetes.io/{{ kubernetes_role }}" }}
        removed_node_labels: "{{ "{{ node_group_details.labels|default([], true) | difference(kubernetes_node_labels|default([], true)) | reject('match', node_role_label) }}" }}"
        removed_node_annotations: "{{ "{{ node_group_details.annotations|default([], true) | difference(kubernetes_node_annotations|default([], true)) }}" }}"
      ansible.builtin.set_fact:
        node_labels: "{{ "{% for l in kubernetes_node_labels|default([], true) %}{{l}}={{kubernetes_node_labels[l]}} {% endfor %}{% for rl in removed_node_labels %}{{rl}}- {% endfor %}" }}"
        node_annotations: "{{ "{% for a in kubernetes_node_annotations|default([], true) %} {{a}}={{kubernetes_node_annotations[a]|quote}} {% endfor %} {% for ra in removed_node_annotations %}{{ra}}- {% endfor %}" }}"
        previous_taints: "{{ "{{ node_group_details.taints | default([], true) }}" }}"
        desired_taints: "{{ "{{ kubernetes_taints | default([], true) }}" }}"
        applied_taints: "{{ "{{ kubernetes_taints | default([], true) }}" }}"

- name: Update control-plane and nodes labels and annotations
  hosts: nodes, control_plane
  tasks:
    # We set here the label that determines the node role because the kubelet can't do it for security reasons.
    # We set by default the role to be the name of the node group in the furyctl.yaml file.
    # We do this only for the regular nodes. We don't need to do this for the control plane because kubeadm configures
    # the kubelet to do it automatically.
    - name: Set nodes role based on the node group's name
      delegate_to: localhost
      ansible.builtin.command: "{{ .paths.kubectl }} {{ "label node {{ inventory_hostname }} node-role.kubernetes.io/{{ kubernetes_role }}= --kubeconfig={{ kubernetes_kubeconfig_path }}admin.conf" }}"
      when: kubernetes_role is defined

    # Update the control plane and nodes labels with what we calculated before only if needed.
    - name: Update node labels
      delegate_to: localhost
      ansible.builtin.command: "{{ .paths.kubectl }} {{ "label node {{ inventory_hostname }} {{ node_labels }} --overwrite --kubeconfig={{ kubernetes_kubeconfig_path }}admin.conf" }}"
      when: node_labels is defined and node_labels|trim not in ['', 'None']

    # Update the control plane and nodes annotations with what we calculated before only if needed.
    - name: Update node annotations
      delegate_to: localhost
      ansible.builtin.command: "{{ .paths.kubectl }} {{ "annotate node {{ inventory_hostname }} {{ node_annotations }} --overwrite --kubeconfig={{ kubernetes_kubeconfig_path }}admin.conf" }}"
      when: node_annotations is defined and node_annotations|trim not in ['', 'None']

    # A taint is identified by its key and effect. We remove only the taints of the previous configuration,
    # so the taints set by Kubernetes or by hand stay on the node.
    - name: Remove the node taints that are no longer in the configuration
      delegate_to: localhost
      vars:
        previous_taint_ids: "{{ "{{ previous_taints | map(attribute='key') | zip(previous_taints | map(attribute='effect')) | map('join', ':') | list }}" }}"
        desired_taint_ids: "{{ "{{ desired_taints | map(attribute='key') | zip(desired_taints | map(attribute='effect')) | map('join', ':') | list }}" }}"
      ansible.builtin.command: "{{ .paths.kubectl }} {{ "taint node {{ inventory_hostname }} {{ item }}- --kubeconfig={{ kubernetes_kubeconfig_path }}admin.conf" }}"
      loop: "{{ "{{ previous_taint_ids | difference(desired_taint_ids) }}" }}"
      register: taint_removal
      # kubectl fails when the taint is not on the node, for example because it was removed by hand.
      failed_when:
        - taint_removal.rc != 0
        - ('taint "' ~ item ~ '" not found') not in taint_removal.stderr

    - name: Update node taints
      delegate_to: localhost
      vars:
        node_taints: "{{ "{% for t in applied_taints %}{{ t.key }}{{ ('=' ~ t.value) if t.value | default('') else '' }}:{{ t.effect }} {% endfor %}" }}"
      ansible.builtin.command: "{{ .paths.kubectl }} {{ "taint node {{ inventory_hostname }} {{ node_taints }} --overwrite --kubeconfig={{ kubernetes_kubeconfig_path }}admin.conf" }}"
      when: applied_taints | length > 0
